import Foundation
import UIKit
import TensorFlowLite

struct CutoutStage {
    let progress: Double
    let title: String
    let mask: UIImage?      // 正方形，对应整图拉伸
}

struct CutoutResult {
    let sticker: UIImage
    let box: CGRect          // 原图归一化坐标
    let solidRatio: Double
}

/// U2Netp 端上抠图：两遍精抠（整图 -> 主体 ROI 再抠一次取较小值）+ 白边 + 投影
final class CutoutService {
    static let shared = CutoutService()

    private let S = 320
    private var interpreter: Interpreter?
    private let mean: [Float] = [0.485, 0.456, 0.406]
    private let invStd: [Float] = [1.0 / 0.229, 1.0 / 0.224, 1.0 / 0.225]

    private init() {}

    func prepare() {
        guard interpreter == nil else { return }
        guard let url = Bundle.main.url(forResource: "u2netp", withExtension: "tflite") else {
            print("[cutout] model missing")
            return
        }
        do {
            let it = try Interpreter(modelPath: url.path)
            try it.allocateTensors()
            interpreter = it
        } catch {
            print("[cutout] init failed: \(error)")
        }
    }

    // MARK: - 对外入口

    /// iPhone 相机的 cgImage 是传感器姿态，必须按 EXIF 方向重绘成 upright
    static func flatten(_ image: UIImage) -> UIImage {
        if image.imageOrientation == .up { return image }
        let fmt = UIGraphicsImageRendererFormat.default()
        fmt.scale = image.scale
        fmt.opaque = false
        let r = UIGraphicsImageRenderer(size: image.size, format: fmt)
        return r.image { _ in image.draw(in: CGRect(origin: .zero, size: image.size)) }
    }

    func cutout(_ input: UIImage, onStage: ((CutoutStage) -> Void)? = nil) -> CutoutResult? {
        prepare()
        CutoutService.report(onStage, 0.10, "正在识别主体", nil)
        let upright = CutoutService.flatten(input)
        guard interpreter != nil, let cg = upright.cgImage else { return nil }

        let work = CutoutService.downscale(cg, maxSide: 1200)
        let wW = work.width, wH = work.height

        guard var alpha = mask(for: work) else { return nil }
        guard let firstBox = CutoutService.box(of: alpha, S) else { return nil }
        CutoutService.report(onStage, 0.40, "已找到主体，正在精修边缘", CutoutService.maskImage(alpha, S))

        // 主体占比校验
        var solid = 0
        for v in alpha where v > 128 { solid += 1 }
        let ratio = Double(solid) / Double(S * S)
        if ratio < 0.02 || ratio > 0.97 { return nil }

        // 方形外扩 1.18 倍
        var sq = CutoutService.square(firstBox, 1.18)

        // 第二遍：在 ROI 上重抠，取较小值
        let px = max(0, min(wW - 8, Int(sq.minX * CGFloat(wW))))
        let py = max(0, min(wH - 8, Int(sq.minY * CGFloat(wH))))
        let pw = max(8, min(wW - px, Int(sq.width * CGFloat(wW))))
        let ph = max(8, min(wH - py, Int(sq.height * CGFloat(wH))))
        if let roi = work.cropping(to: CGRect(x: px, y: py, width: pw, height: ph)),
           let fine = mask(for: roi) {
            alpha = CutoutService.mergeFine(alpha, fine, sq, S)
        }
        CutoutService.report(onStage, 0.66, "边缘收窄中", CutoutService.maskImage(alpha, S))

        // 输出尺寸
        let boxPx = max(64, Int(sq.width * CGFloat(wW)))
        let outSize = min(900, max(320, boxPx))

        // 原图 ROI 像素
        guard let roiCG = work.cropping(to: CGRect(x: px, y: py, width: pw, height: ph)) else {
            return nil
        }
        guard let rgb = CutoutService.rgbPixels(roiCG, width: outSize, height: outSize) else {
            return nil
        }

        // 320 空间的 alpha 子区域 -> outSize
        let sub = CutoutService.subAlpha(alpha, S, sq)
        var alphaBig = CutoutService.resample(sub.data, sub.side, outSize)
        alphaBig = CutoutService.boxBlur(alphaBig, outSize, outSize, 1)   // 抹掉放大后的阶梯

        // 白边：以硬阈值轮廓为基准，两次半程膨胀近似圆形，比单次方形核圆润
        let hard = alphaBig.map { $0 >= 110 ? $0 : 0 }
        let edge = max(4, Int(Double(outSize) * 0.0115))
        let half = max(1, edge / 2)
        var outline = CutoutService.dilate(hard, outSize, outSize, half)
        outline = CutoutService.dilate(outline, outSize, outSize, half)

        CutoutService.report(onStage, 0.86, "正在把它撕下来", CutoutService.maskImage(alpha, S))

        guard let sticker = CutoutService.compose(rgb: rgb, alpha: alphaBig,
                                                  outline: outline, size: outSize) else {
            return nil
        }
        return CutoutResult(sticker: sticker, box: sq, solidRatio: ratio)
    }

    // MARK: - 推理

    private func mask(for cg: CGImage) -> [UInt8]? {
        guard let interp = interpreter else { return nil }
        guard let rgb = CutoutService.rgbPixels(cg, width: S, height: S) else { return nil }

        var input = [Float](repeating: 0, count: S * S * 3)
        for i in 0..<(S * S) {
            for c in 0..<3 {
                let v = Float(rgb[i * 3 + c]) / 255.0
                input[i * 3 + c] = (v - mean[c]) * invStd[c]
            }
        }

        do {
            let data = input.withUnsafeBufferPointer { Data(buffer: $0) }
            try interp.copy(data, toInputAt: 0)
            try interp.invoke()
            let out = try interp.output(at: 0)
            guard out.data.count >= S * S * MemoryLayout<Float>.size else {
                print("[cutout] unexpected output size \(out.data.count)")
                return nil
            }
            var raw = [Float](repeating: 0, count: S * S)
            out.data.withUnsafeBytes { (buf: UnsafeRawBufferPointer) in
                if let p = buf.bindMemory(to: Float.self).baseAddress {
                    for i in 0..<(S * S) { raw[i] = p[i] }
                }
            }

            var lo = Float.greatestFiniteMagnitude
            var hi = -Float.greatestFiniteMagnitude
            for v in raw {
                if v < lo { lo = v }
                if v > hi { hi = v }
            }
            if hi - lo < 0.10 { return nil }

            // 阈值不能太高：网球的白/灰接缝、浅色边缘会被当背景削掉
            let t0 = lo + (hi - lo) * 0.20
            let t1 = lo + (hi - lo) * 0.55
            var alpha = [UInt8](repeating: 0, count: S * S)
            for i in 0..<(S * S) {
                var t = (raw[i] - t0) / (t1 - t0)
                if !t.isFinite { t = 0 }
                if t < 0 { t = 0 }
                if t > 1 { t = 1 }
                alpha[i] = UInt8((t * 255).rounded())
            }

            CutoutService.edgeFade(&alpha, S, max(2, S * 3 / 200))
            alpha = CutoutService.largestParts(alpha, S, 0.55)
            alpha = CutoutService.open(alpha, S, 1)   // 去掉细长"尾巴"
            alpha = CutoutService.median3(alpha, S, S) // 压掉边缘锯齿
            return alpha
        } catch {
            print("[cutout] infer failed: \(error)")
            return nil
        }
    }

    // MARK: - 像素工具

    /// 翻转坐标系绘制，保证返回的 row0 = 图像最上面一行
    static func rgbPixels(_ cg: CGImage, width: Int, height: Int) -> [UInt8]? {
        let byteCount = width * height * 4
        let buf = UnsafeMutablePointer<UInt8>.allocate(capacity: byteCount)
        buf.initialize(repeating: 0, count: byteCount)
        defer { buf.deallocate() }

        let cs = CGColorSpaceCreateDeviceRGB()
        let info = CGImageAlphaInfo.premultipliedLast.rawValue
        guard let ctx = CGContext(data: buf, width: width, height: height,
                                  bitsPerComponent: 8, bytesPerRow: width * 4,
                                  space: cs, bitmapInfo: info) else { return nil }
        ctx.interpolationQuality = .high
        ctx.translateBy(x: 0, y: CGFloat(height))
        ctx.scaleBy(x: 1, y: -1)
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: width, height: height))

        var out = [UInt8](repeating: 0, count: width * height * 3)
        for i in 0..<(width * height) {
            out[i * 3] = buf[i * 4]
            out[i * 3 + 1] = buf[i * 4 + 1]
            out[i * 3 + 2] = buf[i * 4 + 2]
        }
        return out
    }

    static func downscale(_ cg: CGImage, maxSide: Int) -> CGImage {
        let w = cg.width, h = cg.height
        let longest = max(w, h)
        if longest <= maxSide { return cg }
        let scale = Double(maxSide) / Double(longest)
        let nw = max(1, Int(Double(w) * scale))
        let nh = max(1, Int(Double(h) * scale))
        guard let ctx = CGContext(data: nil, width: nw, height: nh, bitsPerComponent: 8,
                                  bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return cg }
        ctx.interpolationQuality = .high
        // 必须翻转：CGImage 原点在左上，CGContext 在左下，不翻转会整张上下颠倒，
        // 后续 box 与 cropping 的坐标就对不上（贴纸会翻 180°、只抠到半个主体）
        ctx.translateBy(x: 0, y: CGFloat(nh))
        ctx.scaleBy(x: 1, y: -1)
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: nw, height: nh))
        return ctx.makeImage() ?? cg
    }

    static func box(of alpha: [UInt8], _ S: Int) -> CGRect? {
        var x0 = S, y0 = S, x1 = -1, y1 = -1
        for y in 0..<S {
            for x in 0..<S where alpha[y * S + x] > 128 {
                if x < x0 { x0 = x }
                if x > x1 { x1 = x }
                if y < y0 { y0 = y }
                if y > y1 { y1 = y }
            }
        }
        if x1 < 0 || y1 < 0 { return nil }
        return CGRect(x: CGFloat(x0) / CGFloat(S), y: CGFloat(y0) / CGFloat(S),
                      width: CGFloat(x1 - x0 + 1) / CGFloat(S),
                      height: CGFloat(y1 - y0 + 1) / CGFloat(S))
    }

    static func square(_ r: CGRect, _ factor: CGFloat) -> CGRect {
        let side = max(r.width, r.height) * factor
        let cx = r.midX, cy = r.midY
        let s = min(1, side)
        var x = cx - s / 2, y = cy - s / 2
        x = max(0, min(1 - s, x))
        y = max(0, min(1 - s, y))
        return CGRect(x: x, y: y, width: s, height: s)
    }

    /// 把第二遍 mask（覆盖 sq 区域）与第一遍取较小值
    static func mergeFine(_ base: [UInt8], _ fine: [UInt8], _ sq: CGRect, _ S: Int) -> [UInt8] {
        var out = base
        let bx0 = Int(sq.minX * CGFloat(S)), bx1 = Int(sq.maxX * CGFloat(S))
        let by0 = Int(sq.minY * CGFloat(S)), by1 = Int(sq.maxY * CGFloat(S))
        let bw = max(1, bx1 - bx0), bh = max(1, by1 - by0)
        let y0 = max(0, by0), y1 = min(S, by1)
        let x0 = max(0, bx0), x1 = min(S, bx1)
        if y0 >= y1 || x0 >= x1 { return out }
        let guardBand = max(2, S / 60)   // ROI 边缘 5 像素内不采信第二遍结果
        for y in y0..<y1 {
            for x in x0..<x1 {
                if x - x0 < guardBand || x1 - x - 1 < guardBand { continue }
                if y - y0 < guardBand || y1 - y - 1 < guardBand { continue }
                let u = Double(x - bx0) / Double(bw) * Double(S - 1)
                let v = Double(y - by0) / Double(bh) * Double(S - 1)
                let fx = min(S - 1, max(0, Int(u)))
                let fy = min(S - 1, max(0, Int(v)))
                let fv = fine[fy * S + fx]
                let idx = y * S + x
                let floorV = UInt8(Double(base[idx]) * 0.75)   // 第二遍的收缩有下限
                let shrink = max(fv, floorV)
                if shrink < out[idx] { out[idx] = shrink }
            }
        }
        return out
    }

    static func subAlpha(_ alpha: [UInt8], _ S: Int, _ sq: CGRect) -> (data: [UInt8], side: Int) {
        let x0 = max(0, min(S - 1, Int(sq.minX * CGFloat(S))))
        let y0 = max(0, min(S - 1, Int(sq.minY * CGFloat(S))))
        let side = max(1, min(S - x0, min(S - y0, Int(sq.width * CGFloat(S)))))
        var out = [UInt8](repeating: 0, count: side * side)
        for y in 0..<side {
            for x in 0..<side {
                let sx = min(S - 1, x0 + x)
                let sy = min(S - 1, y0 + y)
                out[y * side + x] = alpha[sy * S + sx]
            }
        }
        return (out, side)
    }

    /// 双线性放大：最近邻会把 320 的边放大成阶梯，这是贴纸边缘发毛的主因
    static func resample(_ src: [UInt8], _ srcSide: Int, _ dstSide: Int) -> [UInt8] {
        if srcSide == dstSide { return src }
        var out = [UInt8](repeating: 0, count: dstSide * dstSide)
        let scale = Double(srcSide - 1) / Double(max(1, dstSide - 1))
        for y in 0..<dstSide {
            let fy = Double(y) * scale
            var y0 = Int(fy)
            if y0 < 0 { y0 = 0 }
            if y0 > srcSide - 1 { y0 = srcSide - 1 }
            let y1 = min(srcSide - 1, y0 + 1)
            let ty = fy - Double(y0)
            for x in 0..<dstSide {
                let fx = Double(x) * scale
                var x0 = Int(fx)
                if x0 < 0 { x0 = 0 }
                if x0 > srcSide - 1 { x0 = srcSide - 1 }
                let x1 = min(srcSide - 1, x0 + 1)
                let tx = fx - Double(x0)
                let a = Double(src[y0 * srcSide + x0]), b = Double(src[y0 * srcSide + x1])
                let c = Double(src[y1 * srcSide + x0]), d = Double(src[y1 * srcSide + x1])
                let top = a + (b - a) * tx
                let bot = c + (d - c) * tx
                out[y * dstSide + x] = byte(top + (bot - top) * ty)
            }
        }
        return out
    }

    static func edgeFade(_ alpha: inout [UInt8], _ S: Int, _ fade: Int) {
        if fade <= 0 { return }
        for y in 0..<S {
            for x in 0..<S {
                let d = min(min(x, S - 1 - x), min(y, S - 1 - y))
                if d < fade {
                    let f = Double(d) / Double(fade)
                    alpha[y * S + x] = UInt8(Double(alpha[y * S + x]) * f)
                }
            }
        }
    }

    static func largestParts(_ alpha: [UInt8], _ S: Int, _ ratio: Double) -> [UInt8] {
        let n = S * S
        var label = [Int32](repeating: 0, count: n)
        var stack = [Int]()
        var sizes: [Int] = []
        var current: Int32 = 0

        for i in 0..<n where label[i] == 0 && alpha[i] >= 128 {
            current += 1
            var count = 0
            stack.removeAll(keepingCapacity: true)
            stack.append(i)
            label[i] = current
            while let p = stack.popLast() {
                count += 1
                let px = p % S, py = p / S
                for (dx, dy) in [(1, 0), (-1, 0), (0, 1), (0, -1)] {
                    let nx = px + dx, ny = py + dy
                    if nx < 0 || ny < 0 || nx >= S || ny >= S { continue }
                    let q = ny * S + nx
                    if label[q] == 0 && alpha[q] >= 128 {
                        label[q] = current
                        stack.append(q)
                    }
                }
            }
            sizes.append(count)
        }
        if sizes.isEmpty { return alpha }
        let biggest = sizes.max() ?? 0
        var keep = Set<Int32>()
        for (idx, size) in sizes.enumerated() where Double(size) >= Double(biggest) * ratio {
            keep.insert(Int32(idx + 1))
        }
        var out = alpha
        for i in 0..<n where label[i] != 0 && !keep.contains(label[i]) {
            out[i] = 0
        }
        return out
    }

    /// Double -> UInt8 的安全转换（NaN / 溢出都会 fatalError）
    static func byte(_ v: Double) -> UInt8 {
        if !v.isFinite { return 0 }
        if v <= 0 { return 0 }
        if v >= 255 { return 255 }
        return UInt8(v.rounded())
    }

    static func median3(_ a: [UInt8], _ w: Int, _ h: Int) -> [UInt8] {
        var out = a
        var v = [UInt8](repeating: 0, count: 9)
        for y in 0..<h {
            for x in 0..<w {
                var k = 0
                for dy in -1...1 {
                    let yy = min(h - 1, max(0, y + dy))
                    for dx in -1...1 {
                        let xx = min(w - 1, max(0, x + dx))
                        v[k] = a[yy * w + xx]
                        k += 1
                    }
                }
                v.sort()
                out[y * w + x] = v[4]
            }
        }
        return out
    }

    static func erode(_ alpha: [UInt8], _ w: Int, _ h: Int, _ r: Int) -> [UInt8] {
        if r <= 0 { return alpha }
        var tmp = [UInt8](repeating: 0, count: w * h)
        var out = [UInt8](repeating: 0, count: w * h)
        for y in 0..<h {
            for x in 0..<w {
                var m: UInt8 = 255
                let x0 = max(0, x - r), x1 = min(w - 1, x + r)
                for k in x0...x1 where alpha[y * w + k] < m { m = alpha[y * w + k] }
                tmp[y * w + x] = m
            }
        }
        for y in 0..<h {
            let y0 = max(0, y - r), y1 = min(h - 1, y + r)
            for x in 0..<w {
                var m: UInt8 = 255
                for k in y0...y1 where tmp[k * w + x] < m { m = tmp[k * w + x] }
                out[y * w + x] = m
            }
        }
        return out
    }

    /// 开运算：腐蚀再膨胀，削掉细长突出（鼠标线那种"尾巴"）
    static func open(_ a: [UInt8], _ S: Int, _ r: Int) -> [UInt8] {
        guard r > 0 else { return a }
        let e = erode(a, S, S, r)
        var solid = 0
        for v in e where v > 128 { solid += 1 }
        if solid < 60 { return a }          // 主体太细，别削没了
        return dilate(e, S, S, r)
    }

    static func report(_ cb: ((CutoutStage) -> Void)?, _ p: Double, _ t: String, _ m: UIImage?) {
        cb?(CutoutStage(progress: p, title: t, mask: m))
    }

    /// 把 alpha 染成主题绿，供加工页叠加预览
    static func maskImage(_ alpha: [UInt8], _ S: Int) -> UIImage? {
        var rgba = [UInt8](repeating: 0, count: S * S * 4)
        for i in 0..<(S * S) {
            let a = alpha[i]
            if a == 0 { continue }
            let o = i * 4
            rgba[o] = 79
            rgba[o + 1] = 122
            rgba[o + 2] = 98
            rgba[o + 3] = byte(Double(a) * 0.62)
        }
        guard let provider = CGDataProvider(data: Data(rgba) as CFData) else { return nil }
        guard let cg = CGImage(width: S, height: S, bitsPerComponent: 8, bitsPerPixel: 32,
                               bytesPerRow: S * 4, space: CGColorSpaceCreateDeviceRGB(),
                               bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue),
                               provider: provider, decode: nil, shouldInterpolate: true,
                               intent: .defaultIntent) else { return nil }
        return UIImage(cgImage: cg)
    }

    static func dilate(_ alpha: [UInt8], _ w: Int, _ h: Int, _ r: Int) -> [UInt8] {
        if r <= 0 { return alpha }
        var tmp = [UInt8](repeating: 0, count: w * h)
        var out = [UInt8](repeating: 0, count: w * h)
        for y in 0..<h {
            for x in 0..<w {
                var m: UInt8 = 0
                let x0 = max(0, x - r), x1 = min(w - 1, x + r)
                for k in x0...x1 where alpha[y * w + k] > m { m = alpha[y * w + k] }
                tmp[y * w + x] = m
            }
        }
        for y in 0..<h {
            let y0 = max(0, y - r), y1 = min(h - 1, y + r)
            for x in 0..<w {
                var m: UInt8 = 0
                for k in y0...y1 where tmp[k * w + x] > m { m = tmp[k * w + x] }
                out[y * w + x] = m
            }
        }
        return out
    }

    static func blur3(_ src: [UInt8], _ w: Int, _ h: Int, _ r: Int) -> [UInt8] {
        var cur = src
        for _ in 0..<3 { cur = boxBlur(cur, w, h, r) }
        return cur
    }

    static func boxBlur(_ src: [UInt8], _ w: Int, _ h: Int, _ r: Int) -> [UInt8] {
        if r <= 0 { return src }
        var tmp = [UInt8](repeating: 0, count: w * h)
        var out = [UInt8](repeating: 0, count: w * h)
        let span = 2 * r + 1
        for y in 0..<h {
            var sum = 0
            for k in -r...r { sum += Int(src[y * w + min(w - 1, max(0, k))]) }
            for x in 0..<w {
                tmp[y * w + x] = UInt8(sum / span)
                sum -= Int(src[y * w + min(w - 1, max(0, x - r))])
                sum += Int(src[y * w + min(w - 1, max(0, x + r + 1))])
            }
        }
        for x in 0..<w {
            var sum = 0
            for k in -r...r { sum += Int(tmp[min(h - 1, max(0, k)) * w + x]) }
            for y in 0..<h {
                out[y * w + x] = UInt8(sum / span)
                sum -= Int(tmp[min(h - 1, max(0, y - r)) * w + x])
                sum += Int(tmp[min(h - 1, max(0, y + r + 1)) * w + x])
            }
        }
        return out
    }

    // MARK: - 合成

    static func compose(rgb: [UInt8], alpha: [UInt8], outline: [UInt8], size: Int) -> UIImage? {
        let pad = max(12, Int(Double(size) * 0.06))
        let outSide = size + pad * 2

        var shadowBase = [UInt8](repeating: 0, count: size * size)
        for i in 0..<(size * size) {
            shadowBase[i] = UInt8(Double(outline[i]) * 0.235)
        }
        let shadow = blur3(shadowBase, size, size, max(1, Int(Double(pad) * 0.42)))
        let shift = Int(Double(pad) * 0.35)

        var out = [UInt8](repeating: 0, count: outSide * outSide * 4)
        for y in 0..<outSide {
            for x in 0..<outSide {
                let o = (y * outSide + x) * 4
                var ar = 0.0, ag = 0.0, ab = 0.0, aa = 0.0

                func over(_ r: Int, _ g: Int, _ b: Int, _ a: Double) {
                    if a <= 0 { return }
                    let na = a + aa * (1 - a)
                    if na <= 0 { return }
                    ar = (Double(r) * a + ar * aa * (1 - a)) / na
                    ag = (Double(g) * a + ag * aa * (1 - a)) / na
                    ab = (Double(b) * a + ab * aa * (1 - a)) / na
                    aa = na
                }

                // 投影
                let sy = y - pad - shift
                let sx = x - pad
                if sy >= 0 && sy < size && sx >= 0 && sx < size {
                    over(40, 34, 28, Double(shadow[sy * size + sx]) / 255.0)
                }
                // 白边 + 主体
                let ix = x - pad, iy = y - pad
                if ix >= 0 && ix < size && iy >= 0 && iy < size {
                    let idx = iy * size + ix
                    let oa = outline[idx]
                    if oa > 0 { over(255, 255, 255, Double(oa) / 255.0) }
                    let pa = alpha[idx]
                    if pa > 0 {
                        let p = idx * 3
                        over(Int(rgb[p]), Int(rgb[p + 1]), Int(rgb[p + 2]), Double(pa) / 255.0)
                    }
                }

                if aa > 0 {
                    out[o] = CutoutService.byte(ar)
                    out[o + 1] = CutoutService.byte(ag)
                    out[o + 2] = CutoutService.byte(ab)
                    out[o + 3] = CutoutService.byte(aa * 255)
                }
            }
        }

        let cs = CGColorSpaceCreateDeviceRGB()
        guard let provider = CGDataProvider(data: Data(out) as CFData) else { return nil }
        guard let cg = CGImage(width: outSide, height: outSide, bitsPerComponent: 8,
                               bitsPerPixel: 32, bytesPerRow: outSide * 4, space: cs,
                               bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                               provider: provider, decode: nil, shouldInterpolate: true,
                               intent: .defaultIntent) else { return nil }
        return UIImage(cgImage: cg)
    }
}

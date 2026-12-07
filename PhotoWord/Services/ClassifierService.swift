import Foundation
import UIKit
import TensorFlowLite
import AVFoundation

struct WordGuess {
    let word: String
    let zh: String?
    let prob: Float
}

final class ClassifierService {
    static let shared = ClassifierService()

    private var interpreter: Interpreter?
    private var labels: [String] = []
    private var zhMap: [String: String] = [:]
    private let side = 224

    private init() {}

    func prepare() {
        guard interpreter == nil else { return }

        if let url = Bundle.main.url(forResource: "labels", withExtension: "txt"),
           let text = try? String(contentsOf: url, encoding: .utf8) {
            labels = text.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }
        }
        if let url = Bundle.main.url(forResource: "zh", withExtension: "json"),
           let data = try? Data(contentsOf: url),
           let map = try? JSONSerialization.jsonObject(with: data) as? [String: String] {
            zhMap = map
        }
        guard let url = Bundle.main.url(forResource: "mobilenet", withExtension: "tflite") else { return }
        do {
            let it = try Interpreter(modelPath: url.path)
            try it.allocateTensors()
            interpreter = it
        } catch {
            print("[classifier] init failed: \(error)")
        }
    }

    func classify(_ image: UIImage, topK: Int = 5) -> [WordGuess] {
        prepare()
        guard let interp = interpreter, let cg = image.cgImage else { return [] }
        guard let rgb = CutoutService.rgbPixels(cg, width: side, height: side) else { return [] }

        var input = Data(count: side * side * 3)
        input.withUnsafeMutableBytes { buf in
            if let p = buf.bindMemory(to: UInt8.self).baseAddress {
                for i in 0..<(side * side * 3) { p[i] = rgb[i] }
            }
        }

        do {
            try interp.copy(input, toInputAt: 0)
            try interp.invoke()
            let out = try interp.output(at: 0)
            let values = [UInt8](out.data)
            let count = values.count

            var scored: [(Int, Float)] = []
            for i in 0..<count {
                scored.append((i, Float(values[i]) / 256.0))
            }
            scored.sort { $0.1 > $1.1 }

            var out2: [WordGuess] = []
            for (idx, p) in scored {
                if idx == 0 { continue }
                if idx >= labels.count { continue }
                let name = labels[idx]
                if name.isEmpty { continue }
                out2.append(WordGuess(word: name, zh: zhMap[name], prob: p))
                if out2.count >= topK { break }
            }
            return out2
        } catch {
            print("[classifier] infer failed: \(error)")
            return []
        }
    }
}

final class SpeechService {
    static let shared = SpeechService()
    private let synth = AVSpeechSynthesizer()

    func say(_ text: String) {
        if synth.isSpeaking { synth.stopSpeaking(at: .immediate) }
        let u = AVSpeechUtterance(string: text)
        u.voice = AVSpeechSynthesisVoice(language: "en-US")
        u.rate = 0.45
        synth.speak(u)
    }
}

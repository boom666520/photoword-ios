import SwiftUI

/// 加工页：原图打底 + 识别区域实时叠加 + 扫描光带 + 阶段进度
struct ProcessingView: View {
    let photo: UIImage?
    let mask: UIImage?
    let progress: Double
    let title: String

    @State private var scan = false

    private var aspect: CGFloat {
        guard let p = photo, p.size.height > 0 else { return 0.75 }
        return p.size.width / p.size.height
    }

    var body: some View {
        ZStack {
            Color.paper.ignoresSafeArea()

            VStack(spacing: 26) {
                Spacer(minLength: 12)

                card
                    .frame(maxHeight: 430)
                    .padding(.horizontal, 24)

                VStack(spacing: 12) {
                    HStack(spacing: 8) {
                        Image(systemName: "wand.and.stars")
                            .font(.system(size: 13, weight: .medium))
                        Text(title)
                            .font(.system(size: 15, weight: .medium))
                            .contentTransition(.opacity)
                    }
                    .foregroundStyle(Color.moss)

                    GeometryReader { g in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.moss.opacity(0.13))
                            Capsule()
                                .fill(Color.moss)
                                .frame(width: max(6, g.size.width * progress))
                                .animation(.easeInOut(duration: 0.45), value: progress)
                        }
                    }
                    .frame(height: 3)
                    .padding(.horizontal, 64)

                    Text("\(Int(progress * 100))%")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(Color.subInk.opacity(0.6))
                }

                Spacer(minLength: 30)
            }
            .padding(.top, 20)
        }
    }

    private var card: some View {
        ZStack {
            Color.black.opacity(0.04)

            if let p = photo {
                Image(uiImage: p)
                    .resizable()
                    .saturation(0.35)
                    .opacity(0.55)
            }

            if let m = mask {
                Image(uiImage: m)
                    .resizable()
                    .transition(.opacity.animation(.easeOut(duration: 0.3)))
            }

            GeometryReader { g in
                LinearGradient(
                    colors: [.clear, Color.moss.opacity(0.42), Color.white.opacity(0.55), .clear],
                    startPoint: .top, endPoint: .bottom
                )
                .frame(height: 96)
                .offset(y: scan ? g.size.height : -96)
                .onAppear {
                    withAnimation(.linear(duration: 2.1).repeatForever(autoreverses: false)) {
                        scan = true
                    }
                }
            }
            .allowsHitTesting(false)
        }
        .aspectRatio(aspect, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .stroke(Color.black.opacity(0.06), lineWidth: 1)
        )
        .shadow(color: Color.black.opacity(0.10), radius: 22, x: 0, y: 10)
    }
}

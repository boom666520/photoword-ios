import SwiftUI
import UIKit

struct RootView: View {
    @EnvironmentObject private var store: Store

    @State private var tab = 0
    @State private var showCamera = false
    @State private var showLibrary = false
    @State private var processing = false
    @State private var procPhoto: UIImage?
    @State private var procMask: UIImage?
    @State private var procProgress: Double = 0
    @State private var procTitle = "正在识别主体"

    @State private var resultPhoto: UIImage?
    @State private var resultCut: CutoutResult?
    @State private var resultGuesses: [WordGuess] = []
    @State private var showResult = false

    var body: some View {
        ZStack {
            Color.paper.ignoresSafeArea()

            Group {
                if tab == 0 {
                    NavigationStack {
                        WallView(onPick: { showLibrary = true })
                    }
                } else {
                    NavigationStack {
                        ReviewView()
                    }
                }
            }

            if processing {
                ProcessingView(photo: procPhoto, mask: procMask,
                               progress: procProgress, title: procTitle)
                    .transition(.opacity)
                    .zIndex(2)
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if !processing {
                BottomBar(tab: $tab, onShoot: { showCamera = true })
            }
        }
        .fullScreenCover(isPresented: $showCamera) {
            ImagePicker(source: .camera) { img in
                showCamera = false
                if let img { handle(img) }
            }
            .ignoresSafeArea()
        }
        .fullScreenCover(isPresented: $showLibrary) {
            ImagePicker(source: .photoLibrary) { img in
                showLibrary = false
                if let img { handle(img) }
            }
            .ignoresSafeArea()
        }
        .fullScreenCover(isPresented: $showResult) {
            if let photo = resultPhoto {
                ResultView(photo: photo, cut: resultCut, guesses: resultGuesses)
                    .environmentObject(store)
            }
        }
    }

    private func handle(_ image: UIImage) {
        let upright = CutoutService.flatten(image)
        procPhoto = upright
        procMask = nil
        procProgress = 0.04
        procTitle = "正在读取照片"
        withAnimation(.easeOut(duration: 0.2)) { processing = true }

        DispatchQueue.global(qos: .userInitiated).async {
            let cut = CutoutService.shared.cutout(upright) { stage in
                DispatchQueue.main.async {
                    if let m = stage.mask { procMask = m }
                    procProgress = stage.progress
                    procTitle = stage.title
                }
            }
            var subject = upright
            if let box = cut?.box {
                subject = RootView.crop(upright, normalized: box)
            }
            let guesses = ClassifierService.shared.classify(subject, topK: 5)
            DispatchQueue.main.async {
                procProgress = 1
                procTitle = "好了"
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.28) {
                    resultPhoto = upright
                    resultCut = cut
                    resultGuesses = guesses
                    withAnimation(.easeIn(duration: 0.18)) { processing = false }
                    showResult = true
                }
            }
        }
    }

    static func crop(_ image: UIImage, normalized: CGRect) -> UIImage {
        let image = CutoutService.flatten(image)
        guard let cg = image.cgImage else { return image }
        let w = CGFloat(cg.width), h = CGFloat(cg.height)
        let rect = CGRect(x: normalized.minX * w, y: normalized.minY * h,
                          width: max(8, normalized.width * w),
                          height: max(8, normalized.height * h)).integral
        guard let cropped = cg.cropping(to: rect) else { return image }
        return UIImage(cgImage: cropped, scale: image.scale, orientation: image.imageOrientation)
    }
}

struct BottomBar: View {
    @Binding var tab: Int
    var onShoot: () -> Void

    var body: some View {
        HStack(alignment: .center) {
            tabButton("词墙", "square.grid.2x2", 0)
            Spacer(minLength: 0)
            shutter
            Spacer(minLength: 0)
            tabButton("复习", "rectangle.on.rectangle", 1)
        }
        .padding(.horizontal, 28)
        .padding(.top, 8)
        .padding(.bottom, 4)
        .background(.ultraThinMaterial)
        .overlay(alignment: .top) {
            Rectangle().fill(Color.black.opacity(0.08)).frame(height: 0.5)
        }
    }

    private func tabButton(_ title: String, _ symbol: String, _ index: Int) -> some View {
        Button {
            UISelectionFeedbackGenerator().selectionChanged()
            tab = index
        } label: {
            VStack(spacing: 3) {
                Image(systemName: tab == index ? "\(symbol).fill" : symbol)
                    .font(.system(size: 21, weight: .regular))
                Text(title).font(.system(size: 10))
            }
            .foregroundStyle(tab == index ? Color.moss : Color.subInk.opacity(0.7))
            .frame(width: 68)
        }
        .buttonStyle(.plain)
    }

    private var shutter: some View {
        Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            onShoot()
        } label: {
            ZStack {
                Circle().stroke(Color.moss.opacity(0.22), lineWidth: 3.5).frame(width: 70, height: 70)
                Circle().fill(Color.moss).frame(width: 57, height: 57)
                Image(systemName: "camera.fill")
                    .font(.system(size: 22, weight: .medium))
                    .foregroundStyle(.white)
            }
        }
        .buttonStyle(ScaleButtonStyle())
    }
}

struct ScaleButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.93 : 1)
            .animation(.spring(response: 0.22, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

struct ImagePicker: UIViewControllerRepresentable {
    let source: UIImagePickerController.SourceType
    let onImage: (UIImage?) -> Void

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = UIImagePickerController.isSourceTypeAvailable(source) ? source : .photoLibrary
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(onImage: onImage) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let onImage: (UIImage?) -> Void
        init(onImage: @escaping (UIImage?) -> Void) { self.onImage = onImage }

        func imagePickerController(_ picker: UIImagePickerController,
                                   didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            onImage(info[.originalImage] as? UIImage)
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            onImage(nil)
        }
    }
}

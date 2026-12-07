import SwiftUI
import UIKit

struct RootView: View {
    @EnvironmentObject private var store: Store

    @State private var tab = 0
    @State private var showCamera = false
    @State private var showLibrary = false
    @State private var processing = false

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
                Color.paper.ignoresSafeArea()
                VStack(spacing: 16) {
                    ProgressView().progressViewStyle(.circular).tint(.moss)
                    Text("正在把它撕下来…")
                        .font(.system(size: 14))
                        .foregroundStyle(Color.subInk)
                }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            BottomBar(tab: $tab, onShoot: { showCamera = true })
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
        processing = true
        DispatchQueue.global(qos: .userInitiated).async {
            let cut = CutoutService.shared.cutout(image)
            var subject = image
            if let box = cut?.box {
                subject = RootView.crop(image, normalized: box)
            }
            let guesses = ClassifierService.shared.classify(subject, topK: 5)
            DispatchQueue.main.async {
                resultPhoto = image
                resultCut = cut
                resultGuesses = guesses
                processing = false
                showResult = true
            }
        }
    }

    static func crop(_ image: UIImage, normalized: CGRect) -> UIImage {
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

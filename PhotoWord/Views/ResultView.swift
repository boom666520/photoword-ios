import SwiftUI
import UIKit

struct ResultView: View {
    let photo: UIImage
    let cut: CutoutResult?
    let guesses: [WordGuess]

    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss

    @State private var word: String
    @State private var zh: String?
    @State private var appeared = false
    @State private var editing = false
    @State private var draftWord = ""
    @State private var draftZh = ""

    init(photo: UIImage, cut: CutoutResult?, guesses: [WordGuess]) {
        self.photo = photo
        self.cut = cut
        self.guesses = guesses
        _word = State(initialValue: guesses.first?.word ?? "unknown")
        _zh = State(initialValue: guesses.first?.zh)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    sticker
                    wordRow
                    Text(zh ?? "（还没有中文对照）")
                        .font(.system(size: 15))
                        .foregroundStyle(Color.subInk)
                    candidates
                    Text("Look at this \(word)! · Can you say \"\(word)\"?")
                        .font(.system(size: 15))
                        .foregroundStyle(Color.subInk)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 8)
                    actionRow
                    editButton
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 28)
            }
            .background(Color.paper)
            .navigationTitle("新贴纸")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { dismiss() } label: {
                        Image(systemName: "xmark").font(.system(size: 16, weight: .medium))
                    }
                    .tint(Color.ink)
                }
            }
            .alert("改一下", isPresented: $editing) {
                TextField("英语单词", text: $draftWord)
                TextField("中文（可不填）", text: $draftZh)
                Button("算了", role: .cancel) {}
                Button("就这个") {
                    let w = draftWord.trimmingCharacters(in: .whitespaces)
                    let z = draftZh.trimmingCharacters(in: .whitespaces)
                    if !w.isEmpty { word = w }
                    zh = z.isEmpty ? nil : z
                }
            }
        }
        .onAppear {
            withAnimation(.spring(response: 0.5, dampingFraction: 0.62)) { appeared = true }
        }
    }

    private var sticker: some View {
        Group {
            if let cut {
                Image(uiImage: cut.sticker).resizable().scaledToFit()
            } else {
                Image(uiImage: photo).resizable().scaledToFit()
                    .clipShape(RoundedRectangle(cornerRadius: 12))
            }
        }
        .frame(maxHeight: 300)
        .scaleEffect(appeared ? 1 : 0.74)
        .rotationEffect(.degrees(appeared ? -3 : -12))
        .padding(.top, 6)
    }

    private var wordRow: some View {
        HStack(spacing: 8) {
            Text(word)
                .font(.system(size: 27, weight: .semibold))
                .foregroundStyle(Color.ink)
                .lineLimit(2)
                .minimumScaleFactor(0.6)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .background(
                    RoundedRectangle(cornerRadius: 14)
                        .fill(Color.white)
                        .overlay(RoundedRectangle(cornerRadius: 14)
                            .stroke(Color.hairline, lineWidth: 0.5))
                )
            Button {
                UISelectionFeedbackGenerator().selectionChanged()
                SpeechService.shared.say(word)
            } label: {
                Image(systemName: "speaker.wave.2.fill")
                    .font(.system(size: 18))
                    .foregroundStyle(Color.ink)
                    .frame(width: 44, height: 44)
                    .background(Circle().fill(Color.white)
                        .overlay(Circle().stroke(Color.hairline, lineWidth: 0.5)))
            }
            .buttonStyle(ScaleButtonStyle())
        }
    }

    private var candidates: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(Array(guesses.enumerated()), id: \.offset) { _, g in
                    Button {
                        UISelectionFeedbackGenerator().selectionChanged()
                        withAnimation { word = g.word; zh = g.zh }
                    } label: {
                        Text(g.zh == nil ? g.word : "\(g.word) · \(g.zh!)")
                            .font(.system(size: 13))
                            .foregroundStyle(Color.subInk)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 7)
                            .background(Capsule().fill(Color.white)
                                .overlay(Capsule().stroke(Color.hairline, lineWidth: 0.5)))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 2)
        }
        .frame(height: 36)
    }

    private var actionRow: some View {
        HStack(spacing: 26) {
            circleButton("arrow.counterclockwise", 58, false) { dismiss() }
            circleButton("checkmark", 72, true) {
                save()
            }
            circleButton("xmark", 58, false) { dismiss() }
        }
        .padding(.top, 4)
    }

    private var editButton: some View {
        Button {
            draftWord = word
            draftZh = zh ?? ""
            editing = true
        } label: {
            Text("和你认识的名称不一样？点这里改一下")
                .font(.system(size: 13))
                .foregroundStyle(Color.subInk)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(RoundedRectangle(cornerRadius: 12).fill(Color.white)
                    .overlay(RoundedRectangle(cornerRadius: 12)
                        .stroke(Color.hairline, lineWidth: 0.5)))
        }
        .buttonStyle(.plain)
        .padding(.top, 2)
    }

    private func circleButton(_ symbol: String, _ size: CGFloat, _ filled: Bool,
                              _ action: @escaping () -> Void) -> some View {
        Button {
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            action()
        } label: {
            Image(systemName: symbol)
                .font(.system(size: size * 0.38, weight: .semibold))
                .foregroundStyle(filled ? .white : Color.ink)
                .frame(width: size, height: size)
                .background(
                    Circle()
                        .fill(filled ? Color.moss : Color.white)
                        .overlay(Circle().stroke(filled ? Color.clear : Color.hairline, lineWidth: 0.5))
                        .shadow(color: filled ? Color.moss.opacity(0.25) : Color.black.opacity(0.04),
                                radius: filled ? 12 : 6, y: filled ? 5 : 3)
                )
        }
        .buttonStyle(ScaleButtonStyle())
    }

    private func save() {
        store.add(word: word, zh: zh,
                  photo: photo.jpegData(compressionQuality: 0.88),
                  sticker: cut?.sticker.pngData())
        dismiss()
    }
}

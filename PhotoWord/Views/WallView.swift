import SwiftUI
import UIKit

struct WallView: View {
    @EnvironmentObject private var store: Store
    var onPick: () -> Void

    private let columns = [
        GridItem(.flexible(), spacing: 14),
        GridItem(.flexible(), spacing: 14)
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("\(store.words.count) 张贴纸 · 连续 \(store.streak) 天")
                    .font(.system(size: 13))
                    .foregroundStyle(Color.subInk)
                    .padding(.horizontal, 18)

                if store.words.isEmpty {
                    emptyState
                } else {
                    LazyVGrid(columns: columns, spacing: 18) {
                        ForEach(Array(store.words.enumerated()), id: \.element.id) { index, entry in
                            cell(entry, index)
                        }
                    }
                    .padding(.horizontal, 16)
                }
            }
            .padding(.top, 6)
            .padding(.bottom, 24)
        }
        .background(Color.paper)
        .navigationTitle("拍词")
        .navigationBarTitleDisplayMode(.large)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    onPick()
                } label: {
                    Image(systemName: "photo.on.rectangle")
                        .font(.system(size: 17))
                        .foregroundStyle(Color.moss)
                }
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: "square.dashed")
                .font(.system(size: 38, weight: .thin))
                .foregroundStyle(Color.subInk.opacity(0.6))
            Text("墙上还空着")
                .font(.system(size: 19, weight: .semibold))
                .foregroundStyle(Color.ink)
            Text("按下面的绿圆钮，把眼前的东西撕下来")
                .font(.system(size: 14))
                .foregroundStyle(Color.subInk)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 120)
    }

    private func cell(_ entry: WordEntry, _ index: Int) -> some View {
        let angle = Double((index * 37) % 9 - 4) * 0.9
        return VStack(spacing: 5) {
            if let ui = UIImage(contentsOfFile: entry.bestURL.path) {
                Image(uiImage: ui)
                    .resizable()
                    .scaledToFit()
                    .frame(height: 132)
            } else {
                RoundedRectangle(cornerRadius: 8)
                    .fill(Color.white)
                    .frame(height: 132)
            }
            Text(entry.word)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Color.ink)
                .lineLimit(1)
        }
        .rotationEffect(.degrees(angle))
        .contentShape(Rectangle())
        .onTapGesture {
            UISelectionFeedbackGenerator().selectionChanged()
            SpeechService.shared.say(entry.word)
        }
        .contextMenu {
            Button {
                SpeechService.shared.say(entry.word)
            } label: {
                Label("听发音", systemImage: "speaker.wave.2")
            }
            Button(role: .destructive) {
                withAnimation { store.remove(entry) }
            } label: {
                Label("删掉这张", systemImage: "trash")
            }
        }
    }
}

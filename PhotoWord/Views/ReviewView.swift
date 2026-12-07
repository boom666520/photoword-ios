import SwiftUI
import UIKit

struct ReviewView: View {
    @EnvironmentObject private var store: Store

    @State private var index = 0
    @State private var flipped = false

    var body: some View {
        let due = store.dueList

        ScrollView {
            if due.isEmpty {
                emptyState
            } else {
                card(due[min(index, due.count - 1)], remaining: max(0, due.count - index))
            }
        }
        .background(Color.paper)
        .navigationTitle("复习")
        .navigationBarTitleDisplayMode(.large)
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: "checkmark.circle")
                .font(.system(size: 40, weight: .thin))
                .foregroundStyle(Color.moss.opacity(0.8))
            Text("今天没有要复习的")
                .font(.system(size: 19, weight: .semibold))
                .foregroundStyle(Color.ink)
            Text("去撕几张新的吧")
                .font(.system(size: 14))
                .foregroundStyle(Color.subInk)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 140)
    }

    private func card(_ entry: WordEntry, remaining: Int) -> some View {
        VStack(spacing: 14) {
            HStack {
                Text("还剩 \(remaining) 张")
                    .font(.system(size: 13))
                    .foregroundStyle(Color.subInk)
                Spacer()
            }
            .padding(.horizontal, 20)

            ZStack {
                front(entry).opacity(flipped ? 0 : 1)
                back(entry).opacity(flipped ? 1 : 0).rotation3DEffect(.degrees(180), axis: (0, 1, 0))
            }
            .frame(height: 380)
            .rotation3DEffect(.degrees(flipped ? 180 : 0), axis: (0, 1, 0))
            .animation(.spring(response: 0.5, dampingFraction: 0.8), value: flipped)
            .contentShape(Rectangle())
            .onTapGesture {
                UISelectionFeedbackGenerator().selectionChanged()
                flipped.toggle()
            }
            .padding(.horizontal, 20)

            HStack(spacing: 12) {
                gradeButton("忘了", Color(red: 0.85, green: 0.41, blue: 0.37), 0, entry)
                gradeButton("再看看", Color(red: 0.78, green: 0.60, blue: 0.29), 1, entry)
                gradeButton("记住了", Color.moss, 2, entry)
            }
            .padding(.horizontal, 20)
            .padding(.top, 4)
        }
        .padding(.bottom, 24)
    }

    private func front(_ entry: WordEntry) -> some View {
        VStack(spacing: 12) {
            if let ui = UIImage(contentsOfFile: entry.bestURL.path) {
                Image(uiImage: ui).resizable().scaledToFit().frame(maxHeight: 300)
            }
            Text("轻点翻面")
                .font(.system(size: 12))
                .foregroundStyle(Color.subInk)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(RoundedRectangle(cornerRadius: 20).fill(Color.white))
    }

    private func back(_ entry: WordEntry) -> some View {
        VStack(spacing: 12) {
            Text(entry.word)
                .font(.system(size: 32, weight: .semibold))
                .foregroundStyle(Color.ink)
                .multilineTextAlignment(.center)
            if let zh = entry.zh {
                Text(zh).font(.system(size: 16)).foregroundStyle(Color.subInk)
            }
            Text("Look at this \(entry.word)!")
                .font(.system(size: 15))
                .foregroundStyle(Color.subInk)
                .padding(.top, 4)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(RoundedRectangle(cornerRadius: 20).fill(Color.white))
    }

    private func gradeButton(_ title: String, _ tint: Color, _ quality: Int, _ entry: WordEntry) -> some View {
        Button {
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            store.grade(entry, quality: quality)
            withAnimation {
                flipped = false
                index += 1
            }
        } label: {
            Text(title)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(tint)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 13)
                .background(RoundedRectangle(cornerRadius: 14).fill(Color.white)
                    .overlay(RoundedRectangle(cornerRadius: 14)
                        .stroke(tint.opacity(0.35), lineWidth: 1)))
        }
        .buttonStyle(ScaleButtonStyle())
    }
}

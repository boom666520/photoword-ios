import Foundation
import SwiftUI

final class Store: ObservableObject {
    static let shared = Store()

    @Published private(set) var words: [WordEntry] = []

    private var dbURL: URL {
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return dir.appendingPathComponent("words.json")
    }

    static func mediaDir() -> URL {
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("media", isDirectory: true)
        if !FileManager.default.fileExists(atPath: dir.path) {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir
    }

    static func mediaURL(_ name: String) -> URL {
        mediaDir().appendingPathComponent(name)
    }

    init() {
        load()
    }

    func load() {
        guard let data = try? Data(contentsOf: dbURL),
              let list = try? JSONDecoder().decode([WordEntry].self, from: data) else {
            words = []
            return
        }
        words = list.sorted { $0.createdAt > $1.createdAt }
    }

    private func persist() {
        guard let data = try? JSONEncoder().encode(words) else { return }
        try? data.write(to: dbURL, options: .atomic)
    }

    @discardableResult
    func add(word: String, zh: String?, photo: Data?, sticker: Data?) -> WordEntry {
        let ts = Int(Date().timeIntervalSince1970 * 1000)
        let photoName = "s_\(ts).jpg"
        if let photo { try? photo.write(to: Store.mediaURL(photoName)) }
        var stickerName: String? = nil
        if let sticker {
            let name = "k_\(ts).png"
            if (try? sticker.write(to: Store.mediaURL(name))) != nil { stickerName = name }
        }
        let entry = WordEntry(
            id: UUID().uuidString,
            word: word,
            zh: zh,
            photoFile: photoName,
            stickerFile: stickerName,
            createdAt: Date(),
            dueAt: Date(),
            interval: 0,
            reps: 0,
            ease: 2.5
        )
        words.insert(entry, at: 0)
        persist()
        return entry
    }

    func remove(_ entry: WordEntry) {
        words.removeAll { $0.id == entry.id }
        try? FileManager.default.removeItem(at: entry.photoURL)
        if let s = entry.stickerURL { try? FileManager.default.removeItem(at: s) }
        persist()
    }

    /// 0 忘了 / 1 再看看 / 2 记住了
    func grade(_ entry: WordEntry, quality: Int) {
        guard let idx = words.firstIndex(where: { $0.id == entry.id }) else { return }
        var e = words[idx]
        e.reps += 1
        switch quality {
        case 0:
            e.interval = 0
            e.ease = max(1.3, e.ease - 0.2)
            e.dueAt = Date().addingTimeInterval(10 * 60)
        case 1:
            e.interval = max(1, e.interval + 1)
            e.dueAt = Date().addingTimeInterval(Double(e.interval) * 24 * 3600)
        default:
            e.interval = e.reps <= 1 ? 1 : max(2, Int(Double(e.interval) * e.ease))
            e.ease = min(3.0, e.ease + 0.05)
            e.dueAt = Date().addingTimeInterval(Double(e.interval) * 24 * 3600)
        }
        words[idx] = e
        persist()
    }

    var dueList: [WordEntry] {
        let now = Date()
        return words.filter { $0.dueAt <= now }
    }

    var streak: Int {
        let cal = Calendar.current
        let days = Set(words.map { cal.startOfDay(for: $0.createdAt) })
        var count = 0
        var day = cal.startOfDay(for: Date())
        while days.contains(day) {
            count += 1
            guard let prev = cal.date(byAdding: .day, value: -1, to: day) else { break }
            day = prev
        }
        return count
    }
}

extension Color {
    static let paper = Color(red: 0.969, green: 0.957, blue: 0.933)
    static let ink = Color(red: 0.110, green: 0.110, blue: 0.118)
    static let subInk = Color(red: 0.541, green: 0.541, blue: 0.557)
    static let moss = Color(red: 0.310, green: 0.478, blue: 0.384)
    static let hairline = Color(red: 0.910, green: 0.890, blue: 0.855)
}

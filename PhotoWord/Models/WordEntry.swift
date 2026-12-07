import Foundation

struct WordEntry: Identifiable, Codable, Equatable {
    var id: String
    var word: String
    var zh: String?
    var photoFile: String
    var stickerFile: String?
    var createdAt: Date
    var dueAt: Date
    var interval: Int
    var reps: Int
    var ease: Double

    var photoURL: URL { Store.mediaURL(photoFile) }
    var stickerURL: URL? { stickerFile.map { Store.mediaURL($0) } }
    var bestURL: URL { stickerFile != nil ? Store.mediaURL(stickerFile!) : photoURL }
    var hasSticker: Bool { stickerFile != nil }
}

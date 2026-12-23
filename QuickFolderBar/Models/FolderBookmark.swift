import Foundation

package struct FolderBookmark: Identifiable, Codable, Equatable, Sendable {
    package let id: UUID
    package var name: String
    package var bookmarkData: Data
    package var sortOrder: Int
    package var iconName: String
    // Missing in the original 1.0 JSON format.
    package var preferences: BrowserPreferences?

    package init(name: String, bookmarkData: Data, sortOrder: Int) {
        id = UUID()
        self.name = name
        self.bookmarkData = bookmarkData
        self.sortOrder = sortOrder
        preferences = BrowserPreferences()
        iconName = Self.symbol(for: name)
    }

    static func symbol(for name: String) -> String {
        switch name {
        case "Downloads", "下载": return "arrow.down.circle"
        case "Desktop", "桌面": return "desktopcomputer"
        case "Documents", "文稿": return "doc.text"
        case "Pictures", "图片": return "photo"
        case "Movies", "影片": return "film"
        case "Music", "音乐": return "music.note"
        default: return "folder"
        }
    }
}

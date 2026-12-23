import AppKit

package struct FileItem: Identifiable, Sendable {
    package let url: URL
    package var id: URL { url }
    package var name: String { url.lastPathComponent }
    package let isDirectory: Bool
    package let size: Int?
    package let modifiedDate: Date?
    package let createdDate: Date?
    package let addedDate: Date?
    package var lastOpenedDate: Date?
    var hasUsageMetadata = false
    package let kind: String
    package let isImage: Bool

    mutating func loadUsageMetadata() {
        let metadata = NSMetadataItem(url: url)
        lastOpenedDate = metadata?.value(forAttribute: NSMetadataItemLastUsedDateKey) as? Date
        hasUsageMetadata = true
    }

    package var icon: NSImage {
        get async { await IconCache.shared.image(for: self) }
    }
}

// A single background actor coalesces cache misses during fast scrolling.
private actor IconCache {
    static let shared = IconCache()
    private let icons = NSCache<NSString, NSImage>()

    init() { icons.countLimit = 384 }

    func image(for item: FileItem) -> NSImage {
        let key = "\(item.modifiedDate?.timeIntervalSince1970 ?? 0):\(item.url.path)" as NSString
        if let cached = icons.object(forKey: key) { return cached }
        let image = NSWorkspace.shared.icon(forFile: item.url.path)
        icons.setObject(image, forKey: key)
        return image
    }
}


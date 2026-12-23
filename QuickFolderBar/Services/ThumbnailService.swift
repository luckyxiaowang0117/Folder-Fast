import AppKit
import QuickLookThumbnailing

package actor ThumbnailService {
    package static let shared = ThumbnailService()
    private let cache = NSCache<NSString, NSImage>()

    private init() {
        cache.countLimit = 180
        cache.totalCostLimit = 16 * 1024 * 1024
    }

    package func preview(for item: FileItem, scale: CGFloat) async -> NSImage? {
        guard item.isImage, !Task.isCancelled else { return nil }
        let key = "\(scale):\(item.modifiedDate?.timeIntervalSince1970 ?? 0):\(item.url.path)" as NSString
        if let cached = cache.object(forKey: key) { return cached }
        let request = QLThumbnailGenerator.Request(fileAt: item.url, size: NSSize(width: 48, height: 48),
                                                   scale: scale, representationTypes: .thumbnail)
        guard let thumbnail = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request),
              !Task.isCancelled else { return nil }
        let image = thumbnail.nsImage
        cache.setObject(image, forKey: key, cost: Int(48 * 48 * 4 * scale * scale))
        return image
    }
}

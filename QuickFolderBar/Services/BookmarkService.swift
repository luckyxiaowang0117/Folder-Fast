import Foundation

// Reads, imports and the active browser share a lease. An in-flight copy keeps
// its original target accessible even if the user switches tabs.
package final class FolderAccess: Sendable {
    package let url: URL
    package let renewedData: Data?
    private let didStart: Bool

    init(url: URL, stale: Bool) throws {
        let started = url.startAccessingSecurityScopedResource()
        do {
            var relationship = FileManager.URLRelationship.other
            try? FileManager.default.getRelationship(&relationship, of: .trashDirectory, in: .userDomainMask, toItemAt: url)
            let values = try url.resourceValues(forKeys: [.isDirectoryKey])
            guard values.isDirectory == true, relationship != .contains else {
                throw CocoaError(.fileNoSuchFile)
            }
            renewedData = stale ? try BookmarkService.data(for: url) : nil
            self.url = url
            didStart = started
        } catch {
            if started { url.stopAccessingSecurityScopedResource() }
            throw error
        }
    }

    deinit {
        if didStart { url.stopAccessingSecurityScopedResource() }
    }
}

package enum BookmarkService {
    static func data(for url: URL) throws -> Data {
        try url.bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil)
    }

    package static func create(for url: URL) async throws -> Data {
        let started = url.startAccessingSecurityScopedResource()
        defer { if started { url.stopAccessingSecurityScopedResource() } }
        return try data(for: url)
    }

    package static func resolve(_ data: Data) async throws -> FolderAccess {
        var stale = false
        let url = try URL(resolvingBookmarkData: data, options: [.withSecurityScope, .withoutUI],
                          relativeTo: nil, bookmarkDataIsStale: &stale)
        return try FolderAccess(url: url, stale: stale)
    }
}

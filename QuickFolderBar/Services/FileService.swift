import Foundation
import UniformTypeIdentifiers

// These async functions run outside the UI actor. Never dispatch a whole
// directory listing or a recursive copy through the main queue.
package enum FileService {
    static let keys: Set<URLResourceKey> = [.isDirectoryKey, .isPackageKey, .contentModificationDateKey,
                                         .fileSizeKey, .creationDateKey, .addedToDirectoryDateKey,
                                         .localizedTypeDescriptionKey, .contentTypeKey, .isSymbolicLinkKey, .isRegularFileKey]

    static func item(_ url: URL, info: URLResourceValues?) -> FileItem {
        return FileItem(url: url, isDirectory: info?.isDirectory == true && info?.isPackage != true,
                            size: info?.fileSize, modifiedDate: info?.contentModificationDate,
                            createdDate: info?.creationDate, addedDate: info?.addedToDirectoryDate,
                            lastOpenedDate: nil,
                            kind: info?.localizedTypeDescription ?? url.pathExtension,
                            isImage: info?.contentType?.conforms(to: .image) == true)
    }

    package static func read(_ directory: URL) async throws -> [FileItem] {
        let urls = try FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: Array(keys), options: [.skipsHiddenFiles]
        )
        return try urls.map { url in
            try Task.checkCancellation()
            return item(url, info: try? url.resourceValues(forKeys: keys))
        }
    }

    package static func sorted(_ items: [FileItem], by mode: BrowserPreferences) async -> [FileItem] {
        var values = items
        // File access times also change when software reads a file in the
        // background. Ask Spotlight for actual last use, once per listing.
        if mode.sort == .lastOpened {
            for index in values.indices where !values[index].hasUsageMetadata {
                if Task.isCancelled { return [] }
                values[index].loadUsageMetadata()
            }
        }
        return values.sorted(by: mode.precedes)
    }

    @discardableResult
    package static func trash(_ url: URL) async throws -> URL? {
        var result: NSURL?
        try FileManager.default.trashItem(at: url, resultingItemURL: &result)
        return result as URL?
    }

    @discardableResult
    package static func copy(_ source: URL, to directory: URL) async throws -> URL {
        let started = source.startAccessingSecurityScopedResource()
        defer { if started { source.stopAccessingSecurityScopedResource() } }
        let fm = FileManager.default
        let isDirectory = try source.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true
        if isDirectory {
            let origin = source.standardizedFileURL.resolvingSymlinksInPath()
            let target = directory.standardizedFileURL.resolvingSymlinksInPath()
            var relationship = FileManager.URLRelationship.other
            try fm.getRelationship(&relationship, ofDirectoryAt: origin, toItemAt: target)
            guard relationship == .other else { throw CocoaError(.fileWriteInvalidFileName) }
        }
        let name = source.lastPathComponent
        let ext = isDirectory ? "" : source.pathExtension
        let stem = ext.isEmpty ? name : source.deletingPathExtension().lastPathComponent
        var number = 1
        while true {
            try Task.checkCancellation()
            let suffix = ext.isEmpty ? "" : "." + ext
            let candidate = number == 1 ? name : "\(stem) \(number)\(suffix)"
            let destination = directory.appendingPathComponent(candidate, isDirectory: isDirectory)
            // copyItem refuses existing destinations, including a collision
            // introduced by a concurrent Finder operation.
            do {
                try fm.copyItem(at: source, to: destination)
                return destination
            } catch let error as CocoaError where error.code == .fileWriteFileExists {
                number += 1
            }
        }
    }
}

package enum FileTransfer {
    private static let type = UTType.fileURL.identifier

    package static func provider(for url: URL) -> NSItemProvider {
        let provider = NSItemProvider(contentsOf: url) ?? NSItemProvider(object: url as NSURL)
        provider.suggestedName = url.lastPathComponent
        if !provider.hasItemConformingToTypeIdentifier(type) {
            provider.registerDataRepresentation(forTypeIdentifier: type, visibility: .all) { completion in
                completion(url.dataRepresentation, nil)
                return nil
            }
        }
        return provider
    }

    @MainActor
    package static func url(from provider: NSItemProvider) async throws -> URL {
        try await withCheckedThrowingContinuation { continuation in
            provider.loadItem(forTypeIdentifier: type, options: nil) { item, error in
                let result: URL?
                switch item {
                case let value as URL: result = value
                case let data as Data: result = URL(dataRepresentation: data, relativeTo: nil)
                case let string as String: result = URL(string: string)
                default: result = nil
                }
                if let result, result.isFileURL {
                    continuation.resume(returning: result)
                } else {
                    continuation.resume(throwing: error ?? CocoaError(.fileReadUnsupportedScheme))
                }
            }
        }
    }
}

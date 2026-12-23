import Foundation
import Darwin

package struct MenuFailure: LocalizedError, Sendable {
    package let errorDescription: String?
    package init(_ message: String) { errorDescription = message }
}

package enum MenuFiles {
    package static func create(_ template: MenuEntry, in directory: URL, name: String) throws -> URL {
        let custom = template.url
        let ext = custom?.pathExtension ?? template.id
        var title = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, !title.contains("/"), !title.contains(":"), !title.contains("\0"),
              title != ".", title != ".." else { throw MenuFailure("请输入有效的文件名。") }
        if !ext.isEmpty && (title as NSString).pathExtension.lowercased() != ext.lowercased() { title += "." + ext }
        let file = unique(directory.appendingPathComponent(title))
        let office = ["docx", "xlsx", "pptx"].contains(ext)
        if let custom {
            try FileManager.default.copyItem(at: custom, to: file)
        } else if office {
            guard let sample = Bundle.main.url(forResource: "Blank", withExtension: ext, subdirectory: "Templates")
            else { throw MenuFailure("安装包中缺少此模板。") }
            try FileManager.default.copyItem(at: sample, to: file)
        } else {
            let samples = ["rtf": "{\\rtf1\\ansi\\deff0\\par}", "json": "{}\n",
                           "xml": "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<root/>\n",
                           "html": "<!doctype html>\n<html lang=\"zh\"><meta charset=\"utf-8\"><title></title><body></body></html>"]
            try Data((samples[ext] ?? "").utf8).write(to: file, options: .withoutOverwriting)
        }
        return file
    }

    package static func unique(_ url: URL, folder: Bool = false) -> URL {
        let ext = folder ? "" : url.pathExtension
        let stem = ext.isEmpty ? url.lastPathComponent : url.deletingPathExtension().lastPathComponent
        var next = url
        var i = 2
        while exists(next) {
            next = url.deletingLastPathComponent().appendingPathComponent(stem + " \(i)" + (ext.isEmpty ? "" : "." + ext))
            i += 1
        }
        return next
    }

    package static func exists(_ url: URL) -> Bool {
        var info = stat()
        return lstat(url.path, &info) == 0
    }

    package static func setHidden(_ hidden: Bool, at url: URL) throws {
        let info = try url.resourceValues(forKeys: [.isSymbolicLinkKey,.isVolumeKey])
        guard !url.lastPathComponent.hasPrefix("."), info.isSymbolicLink != true, info.isVolume != true
        else { throw MenuFailure("不改变点号文件、磁盘根目录或符号链接的隐藏属性。") }
        var values = URLResourceValues()
        values.isHidden = hidden
        var target = url
        try target.setResourceValues(values)
        target.removeAllCachedResourceValues()
        guard try target.resourceValues(forKeys: [.isHiddenKey]).isHidden == hidden
        else { throw MenuFailure("此磁盘没有保存隐藏属性。") }
    }

    package static func hidden(in directory: URL) throws -> [URL] {
        let keys: Set<URLResourceKey> = [.isHiddenKey,.isSymbolicLinkKey]
        return try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: Array(keys))
            .filter { url in
                guard !url.lastPathComponent.hasPrefix("."), let info = try? url.resourceValues(forKeys: keys) else { return false }
                return info.isHidden == true && info.isSymbolicLink != true
            }.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
    }
}

package enum Conflict: Sendable { case keep, skip, replace, cancel }
package enum SafeTransfer {
    private static var fm: FileManager { .default }
    private struct Stamp: Equatable {
        let device, inode, size: UInt64
        let modified: Date
        let kind: FileAttributeType
        init(_ url: URL) throws {
            let a = try fm.attributesOfItem(atPath: url.path)
            device = (a[.systemNumber] as? NSNumber)?.uint64Value ?? 0
            inode = (a[.systemFileNumber] as? NSNumber)?.uint64Value ?? 0
            size = (a[.size] as? NSNumber)?.uint64Value ?? 0
            modified = a[.modificationDate] as? Date ?? .distantPast
            kind = a[.type] as? FileAttributeType ?? .typeUnknown
        }
    }

    private static func manifest(_ base: URL, progress: Progress) throws -> [String: Stamp] {
        var result = [String: Stamp]()
        var todo = [(base, "")]
        let device = try Stamp(base).device
        while let (item, relative) = todo.popLast() {
            if progress.isCancelled { throw CancellationError() }
            let stamp = try Stamp(item)
            guard stamp.device == device, [.typeDirectory,.typeRegular,.typeSymbolicLink].contains(stamp.kind)
            else { throw MenuFailure("目录含其他挂载卷或特殊文件，操作已停止。") }
            result[relative] = stamp
            if stamp.kind == .typeDirectory {
                todo += try fm.contentsOfDirectory(at: item, includingPropertiesForKeys: nil).map { ($0, relative + "/" + $0.lastPathComponent) }
            }
        }
        return result
    }

    private static func verify(_ source: URL, _ copy: URL, _ before: [String: Stamp], _ progress: Progress) throws {
        let after = try manifest(copy, progress: progress)
        guard before.count == after.count else { throw MenuFailure("复制后的目录内容不一致。") }
        for (path, original) in before {
            let a = URL(fileURLWithPath: source.path + path)
            let b = URL(fileURLWithPath: copy.path + path)
            let invalid = MenuFailure("校验失败，已保留原文件“\(a.lastPathComponent)”。")
            guard let new = after[path], original.kind == new.kind else { throw invalid }
            if original.kind == .typeSymbolicLink {
                guard try fm.destinationOfSymbolicLink(atPath: a.path) == fm.destinationOfSymbolicLink(atPath: b.path) else { throw invalid }
                continue
            }
            // Verify resource forks and Finder metadata as well as the data fork.
            for key in ["com.apple.ResourceFork","com.apple.FinderInfo","com.apple.metadata:_kMDItemUserTags"] {
                let length = getxattr(a.path, key, nil, 0, 0, XATTR_NOFOLLOW)
                if length > 0 {
                    guard getxattr(b.path, key, nil, 0, 0, XATTR_NOFOLLOW) == length else { throw invalid }
                    var offset = 0
                    while offset < length {
                        if progress.isCancelled { throw CancellationError() }
                        let size = min(1_048_576, length - offset)
                        var left = [UInt8](repeating: 0, count: size), right = left
                        guard let pos = UInt32(exactly: offset),
                              getxattr(a.path, key, &left, size, pos, XATTR_NOFOLLOW) == size,
                              getxattr(b.path, key, &right, size, pos, XATTR_NOFOLLOW) == size,
                              left == right else { throw invalid }
                        offset += size
                    }
                }
            }
            if original.kind != .typeRegular { continue }
            guard original.size == new.size else { throw invalid }
            let input = try FileHandle(forReadingFrom: a)
            defer { try? input.close() }
            let output = try FileHandle(forReadingFrom: b)
            defer { try? output.close() }
            while let part = try input.read(upToCount: 1_048_576), !part.isEmpty {
                if progress.isCancelled { throw CancellationError() }
                guard try output.read(upToCount: part.count) == part else { throw invalid }
                progress.completedUnitCount += Int64(part.count)
            }
        }
        guard try manifest(source, progress: progress) == before else { throw MenuFailure("源文件在传输时发生变化，未移除原件。") }
    }

    private static func stage(_ source: URL, _ target: URL, _ progress: Progress) throws {
        guard let state = copyfile_state_alloc() else { throw CocoaError(.fileWriteUnknown) }
        defer { copyfile_state_free(state) }
        let callback: copyfile_callback_t = { what, stage, state, _, _, context in
            guard let context else { return COPYFILE_QUIT }
            let p = Unmanaged<Progress>.fromOpaque(context).takeUnretainedValue()
            if p.isCancelled || stage == COPYFILE_ERR { return COPYFILE_QUIT }
            if what == COPYFILE_COPY_DATA && stage == COPYFILE_PROGRESS {
                var copied: off_t = 0
                copyfile_state_get(state, UInt32(COPYFILE_STATE_COPIED), &copied)
                p.completedUnitCount = max(p.completedUnitCount, min(copied, p.totalUnitCount / 2))
            }
            return COPYFILE_CONTINUE
        }
        copyfile_state_set(state, UInt32(COPYFILE_STATE_STATUS_CTX), Unmanaged.passUnretained(progress).toOpaque())
        copyfile_state_set(state, UInt32(COPYFILE_STATE_STATUS_CB), unsafeBitCast(callback, to: UnsafeRawPointer.self))
        let flags = copyfile_flags_t(COPYFILE_ALL | COPYFILE_RECURSIVE | COPYFILE_NOFOLLOW | COPYFILE_EXCL)
        let result = copyfile(source.path, target.path, state, flags)
        let code = errno
        if progress.isCancelled { throw CancellationError() }
        if result != 0 { throw NSError(domain: NSPOSIXErrorDomain, code: Int(code)) }
    }

    @discardableResult
    package static func run(_ source: URL, to directory: URL, move: Bool, conflict: Conflict,
                            progress: Progress) throws -> URL? {
        if progress.isCancelled || conflict == .cancel { throw CancellationError() }
        let old = try Stamp(source)
        guard try source.resourceValues(forKeys: [.isVolumeKey]).isVolume != true else { throw MenuFailure("不能移动或拷贝整个挂载卷。") }
        let root = directory.standardizedFileURL.resolvingSymlinksInPath()
        let resolved = source.standardizedFileURL.resolvingSymlinksInPath()
        var target = directory.appendingPathComponent(source.lastPathComponent, isDirectory: old.kind == .typeDirectory)
        if old.kind == .typeDirectory {
            var relation = FileManager.URLRelationship.other
            try fm.getRelationship(&relation, ofDirectoryAt: resolved, toItemAt: root)
            guard relation == .other else { throw MenuFailure("不能将文件夹放入自身或其子目录。") }
        }
        var replacement: Stamp?
        if MenuFiles.exists(target) {
            let previous = try Stamp(target)
            let identical = previous.device == old.device && previous.inode == old.inode
            if move && identical { return nil }
            switch conflict {
            case .cancel: throw CancellationError()
            case .skip: return nil
            case .keep: target = MenuFiles.unique(target, folder: old.kind == .typeDirectory)
            case .replace:
                guard !identical, previous.kind == .typeRegular, old.kind == .typeRegular else {
                    throw MenuFailure("仅支持替换不同的普通文件，文件夹请选保留两者。")
                }
                replacement = previous
            }
        }
        let destination = try Stamp(root)
        let same = destination.device == old.device
        func commit(_ staged: URL) throws {
            if progress.isCancelled { throw CancellationError() }
            let now = try Stamp(directory.standardizedFileURL.resolvingSymlinksInPath())
            guard now.device == destination.device, now.inode == destination.inode,
                  try Stamp(source) == old else { throw MenuFailure("源文件或目标位置发生变化，操作已停止。") }
            if let replacement, try Stamp(target) != replacement { throw MenuFailure("目标已更改，未覆盖文件。") }
            let flags = UInt32(replacement == nil ? RENAME_EXCL : RENAME_SWAP)
            guard renamex_np(staged.path, target.path, flags) == 0 else {
                let error = errno
                if error == ENOTSUP || error == EINVAL || error == ENOSYS {
                    // exFAT lacks RENAME_EXCL and RENAME_SWAP. Foundation moveItem refuses collisions.
                    if replacement == nil {
                        try fm.moveItem(at: staged, to: target)
                    } else {
                        let backup = directory.appendingPathComponent("QuickFolderBar 备份-" + UUID().uuidString)
                        try fm.moveItem(at: target, to: backup)
                        do { try fm.moveItem(at: staged, to: target) }
                        catch {
                            do { try fm.moveItem(at: backup, to: target) }
                            catch { throw MenuFailure("替换中断，原件保留在 " + backup.path) }
                            throw error
                        }
                        try? fm.removeItem(at: backup)
                    }
                    return
                }
                throw NSError(domain: NSPOSIXErrorDomain, code: Int(error))
            }
        }
        if same && move && replacement == nil {
            try commit(source)
        } else {
            let before = try manifest(source, progress: progress)
            let bytes = try before.values.filter { $0.kind == .typeRegular }.reduce(Int64(0)) { sum, item in
                guard item.size <= UInt64(Int64.max / 2 - sum) else { throw MenuFailure("文件总大小超过传输上限。") }
                return sum + Int64(item.size)
            }
            progress.totalUnitCount = max(2, bytes * 2)
            if let free = try root.resourceValues(forKeys: [.volumeAvailableCapacityKey]).volumeAvailableCapacity, free < bytes {
                throw MenuFailure("目标磁盘剩余空间不足。")
            }
            let temp = directory.appendingPathComponent(".QuickFolderBar-" + UUID().uuidString)
            try fm.createDirectory(at: temp, withIntermediateDirectories: false)
            defer { try? fm.removeItem(at: temp) }
            let part = temp.appendingPathComponent(source.lastPathComponent)
            try stage(source, part, progress)
            progress.completedUnitCount = bytes
            try verify(source, part, before, progress)
            let stagedID = try Stamp(part)
            try commit(part)
            if move {
                do {
                    guard !progress.isCancelled, try Stamp(target) == stagedID,
                          try manifest(source, progress: progress) == before else { throw CancellationError() }
                    var trashed: NSURL?
                    try fm.trashItem(at: source, resultingItemURL: &trashed)
                    #if VOLUME_PROBE
                    if let trashed, source.deletingLastPathComponent().lastPathComponent.hasPrefix("QFB-volume-") {
                        try? fm.removeItem(at: trashed as URL)
                    }
                    #endif
                } catch { throw MenuFailure("已完成拷贝，原文件仍然保留。\(error.localizedDescription)") }
            }
        }
        progress.completedUnitCount = progress.totalUnitCount
        return target
    }
}

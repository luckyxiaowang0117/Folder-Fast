import AppKit
import FolderCore
import FolderUI
import SwiftUI

struct Failure: Error, CustomStringConvertible {
    let description: String
    init(_ description: String) { self.description = description }
}

@main
@MainActor
struct Checks {
    static let fm = FileManager.default

    static func main() async {
        setbuf(stdout, nil)
        do {
            guard Bundle.main.bundleIdentifier == "local.quickfolderbar.FolderChecks" else {
                throw Failure("请使用 ./check.sh 在独立的测试沙盒中运行。")
            }
            if CommandLine.arguments.contains("--seed") {
                try await seed()
            } else {
                try await run()
            }
        } catch {
            print("FAIL  \(error)")
            exit(1)
        }
    }

    static func check(_ value: Bool, _ title: String) throws {
        guard value else { throw Failure(title) }
        print("PASS  \(title)")
    }

    static func wait(_ title: String, until predicate: () -> Bool) async throws {
        for _ in 0..<500 {
            if predicate() { return }
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        throw Failure("等待超时：\(title)")
    }

    static func render(_ browser: BrowserViewModel, dark: Bool, menu: Bool = false, fd: Int32 = 3) async throws {
        let panel = PopoverContentView(browser: browser, store: browser.store, showBookmarks: menu)
        let host = NSHostingView(rootView: panel)
        host.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        let size = NSSize(width: 760, height: 500)
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: .borderless,
                              backing: .buffered, defer: false)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        try await Task.sleep(nanoseconds: 250_000_000)
        try await wait("面板刷新") { !browser.loading && !browser.search.running }
        if browser.searching { try await Task.sleep(nanoseconds: 220_000_000) }
        host.layoutSubtreeIfNeeded()
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { throw Failure("无法创建面板快照") }
        host.cacheDisplay(in: host.bounds, to: rep)
        try check(host.fittingSize == size && host.bounds.size == size, "\(dark ? "深色" : "浅色")\(menu ? "书签菜单" : browser.store.folders.isEmpty ? "空状态" : browser.store.preferences.display == .list ? "列表" : "图标") 760 × 500 pt")
        try check(!window.isOpaque && window.backgroundColor.alphaComponent == 0 &&
                  host.layer?.cornerRadius == 32 && host.layer?.masksToBounds == true,
                  "透明窗口与 32 pt 圆角裁切")
        if let image = rep.representation(using: .png, properties: [:]) {
            let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: false)
            try handle.write(contentsOf: image)
        }
        window.contentView = nil
    }

    static func restartFixture() throws -> URL {
        let support = try fm.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                 appropriateFor: nil, create: true)
        return support.appendingPathComponent("RestartFixture", isDirectory: true)
    }

    static func seed() async throws {
        let fixture = try restartFixture()
        try fm.createDirectory(at: fixture, withIntermediateDirectories: true)
        let store = FolderStore()
        let file = fixture.appendingPathComponent("跨进程.txt")
        try Data("clipboard test".utf8).write(to: file)
        let files = try await FileService.read(fixture)
        guard let sample = files.first(where: { $0.url == file }) else { throw Failure("缺少剪贴板样本") }
        let board = NSPasteboard.withUniqueName()
        BrowserViewModel(store: store).copy(sample, pathOnly: false, to: board)
        UserDefaults.standard.set(board.name.rawValue, forKey: "checkPasteboard")
        store.add(name: "重启测试", data: try await BookmarkService.create(for: fixture))
        let browser = BrowserViewModel(store: store)
        browser.configure { $0.display = .list; $0.sort = .kind; $0.reversed = true; $0.foldersFirst = false }
        try check(UserDefaults.standard.synchronize(), "保存跨进程测试书签")
    }

    static func verifyRestart() async throws {
        let fixture = try restartFixture()
        let moved = fixture.deletingLastPathComponent().appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer {
            try? fm.removeItem(at: fixture)
            try? fm.removeItem(at: moved)
        }
        guard let name = UserDefaults.standard.string(forKey: "checkPasteboard") else { throw Failure("剪贴板标识") }
        let board = NSPasteboard(name: NSPasteboard.Name(name))
        defer {
            board.releaseGlobally()
            UserDefaults.standard.removeObject(forKey: "checkPasteboard")
        }
        let pasted = board.readObjects(forClasses: [NSURL.self])?.first as? URL
        guard let pasted else { throw Failure("无法跨进程读取剪贴板文件") }
        let contents = try Data(contentsOf: pasted)
        try check(pasted.path == fixture.appendingPathComponent("跨进程.txt").path && contents == Data("clipboard test".utf8),
                  "跨进程粘贴文件并读取内容（独立剪贴板）")
        let restored = BrowserViewModel(store: FolderStore())
        defer { restored.close() }
        let preferences = restored.store.preferences
        try check(preferences.display == .list && preferences.sort == .kind && !preferences.foldersFirst &&
                  preferences.reversed, "进程重启后恢复独立视图和排序偏好")
        restored.reload()
        try await wait("重启") { !restored.loading }
        try check(restored.canUseDirectory && restored.directory?.lastPathComponent == fixture.lastPathComponent,
                  "进程重启后恢复书签")
        try fm.moveItem(at: fixture, to: moved)
        restored.reload()
        try await wait("移动目录") { !restored.loading }
        if restored.unavailable {
            try check(restored.items.isEmpty && !restored.canUseDirectory, "移动目录后安全显示不可访问")
        } else {
            try check(restored.directory?.lastPathComponent == moved.lastPathComponent && restored.canUseDirectory,
                      "书签跟踪已移动的目录")
            let refreshed = BrowserViewModel(store: FolderStore())
            refreshed.reload()
            try await wait("重新读取移动的书签") { !refreshed.loading }
            try check(refreshed.directory == restored.directory && refreshed.canUseDirectory, "移动后的书签可再次读取")
            refreshed.close()
        }
    }

    static func run() async throws {
        _ = NSApplication.shared
        try await verifyRestart()
        try check(NSImage(systemSymbolName: "folder.badge.gearshape", accessibilityDescription: nil) != nil,
                  "菜单栏图标可用")
        let defaults = UserDefaults.standard
        let keys = ["folders", "selectedID", "sortMode", "searchScope"]
        let folder = fm.temporaryDirectory.appendingPathComponent("QFB-\(UUID())", isDirectory: true)
        let primary = folder.appendingPathComponent("资料", isDirectory: true)
        let secondary = folder.appendingPathComponent("空目录", isDirectory: true)
        let sub = primary.appendingPathComponent("Z 子目录", isDirectory: true)
        let source = folder.appendingPathComponent("Report.pdf")
        let original = primary.appendingPathComponent("Report.pdf")
        let text = primary.appendingPathComponent("a.txt")
        defer {
            try? fm.removeItem(at: folder)
            for key in keys { defaults.removeObject(forKey: key) }
        }
        for key in keys { defaults.removeObject(forKey: key) }
        try fm.createDirectory(at: sub, withIntermediateDirectories: true)
        try fm.createDirectory(at: secondary, withIntermediateDirectories: true)
        try Data("original".utf8).write(to: original)
        try Data("incoming".utf8).write(to: source)
        try Data("sample".utf8).write(to: text)
        try fm.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -86400)], ofItemAtPath: text.path)
        try Data().write(to: primary.appendingPathComponent(".hidden"))
        let legacy = FolderBookmark(name: "资料", bookmarkData: try await BookmarkService.create(for: primary), sortOrder: 0)
        var old = try JSONSerialization.jsonObject(with: JSONEncoder().encode(legacy)) as! [String: Any]
        old.removeValue(forKey: "preferences")
        defaults.set(try JSONSerialization.data(withJSONObject: [old]), forKey: "folders")
        defaults.set("name", forKey: "sortMode")
        let migrated = FolderStore()
        try check(migrated.preferences.display == .list && migrated.preferences.sort == .name &&
                  migrated.selected?.bookmarkData == legacy.bookmarkData && migrated.selectedID == legacy.id,
                  "迁移 1.0 书签，保留授权、排序与列表模式")
        for key in keys { defaults.removeObject(forKey: key) }
        let store = FolderStore()
        let browser = BrowserViewModel(store: store)
        defer { browser.close() }
        browser.reload()
        try check(store.folders.isEmpty && browser.items.isEmpty && !browser.loading && !browser.unavailable,
                  "首次启动无书签")
        try await render(browser, dark: false)
        await browser.pin(primary)
        try await wait("书签") { !browser.loading }
        guard let first = store.selectedID, browser.canUseDirectory else {
            throw Failure(browser.message ?? "书签解析失败")
        }
        try check(browser.items.map(\.name) == ["Z 子目录", "Report.pdf", "a.txt"], "沙盒书签、隐藏文件、文件夹优先和修改时间倒序")
        guard let sample = browser.items.first(where: { $0.name == "Report.pdf" }) else {
            throw Failure("文件列表缺少样本")
        }
        try check(sample.size == 8 && sample.modifiedDate != nil, "文件元数据")
        try await render(browser, dark: true, fd: 4)
        browser.query = "epOR"
        try await wait("实时搜索") { browser.items.count == 1 }
        try check(browser.items.first?.url == original, "大小写不敏感的包含匹配")
        browser.query = "no match"
        try await wait("无结果") { !browser.search.running && browser.items.isEmpty }
        try check(!browser.unavailable, "无结果状态")
        browser.query = ""
        browser.setSort(.name)
        try await wait("排序") { !browser.loading }
        try check(browser.items.map(\.name) == ["Z 子目录", "a.txt", "Report.pdf"], "按名称升序")
        browser.open(browser.items[0])
        try await wait("下钻") { !browser.loading }
        try check(browser.canGoBack && browser.items.isEmpty && browser.canUseDirectory, "进入空子目录")
        browser.goBack()
        try await wait("返回") { !browser.loading }
        try check(!browser.canGoBack && browser.items.count == 3, "返回上一级")
        browser.open(browser.items[0])
        browser.select(first)
        try await wait("重置") { !browser.loading }
        try check(browser.navigationStack.count == 1 && browser.items.count == 3, "点击书签重置导航并取消过期请求")
        await browser.pin(secondary)
        try await wait("添加空目录") { !browser.loading }
        guard let second = store.selectedID, first != second else { throw Failure("第二书签") }
        store.rename(first, to: " 本地资料 ")
        store.move(second, by: -1)
        let restored = FolderStore()
        try check(restored.folders.map(\.name) == ["空目录", "本地资料"] && restored.folders.last?.preferences?.sort == .name && restored.preferences.sort == .modified &&
                  restored.selectedID == second, "书签重命名、重排和排序偏好持久化")
        let reopened = BrowserViewModel(store: restored)
        reopened.select(first)
        try await wait("恢复") { !reopened.loading }
        try check(reopened.items.count == 3 && reopened.canUseDirectory, "从 UserDefaults 的 JSON 重新打开书签")
        reopened.close()

        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        browser.copy(sample, pathOnly: true, to: board)
        try check(board.string(forType: .string) == original.path, "复制完整路径（独立剪贴板）")
        browser.copy(sample, pathOnly: false, to: board)
        try check(board.types?.contains(.fileURL) == true, "剪贴板声明文件 URL 类型")

        let provider = FileTransfer.provider(for: source)
        let loaded = try await FileTransfer.url(from: provider)
        try check(loaded.path == source.path, "NSItemProvider 拖出与拖入的文件 URL 往返")
        let folderProvider = FileTransfer.provider(for: sub)
        let loadedFolder = try await FileTransfer.url(from: folderProvider)
        try check(loadedFolder.path == sub.path, "文件夹拖放 URL 往返")

        browser.select(first)
        try await wait("拖入前刷新") { !browser.loading }
        try check(browser.receive([provider, FileTransfer.provider(for: source)]), "接受多文件拖入")
        browser.select(second)
        try await wait("复制") { browser.importing == 0 && !browser.loading }
        let copy2 = primary.appendingPathComponent("Report 2.pdf")
        let copy3 = primary.appendingPathComponent("Report 3.pdf")
        let data = try [original, copy2, copy3, source].map { try Data(contentsOf: $0) }
        try check(data == ["original", "incoming", "incoming", "incoming"].map { Data($0.utf8) } &&
                  browser.items.isEmpty, "重名递增、原件不覆盖、切换书签不改变复制目标")
        let extra = folder.appendingPathComponent("导入.txt")
        try Data("sample".utf8).write(to: extra)
        let broken = NSItemProvider(object: "unsupported" as NSString)
        try check(browser.receive([broken, FileTransfer.provider(for: extra)]), "接受混合拖入")
        try await wait("拖入后自动刷新") { browser.importing == 0 && !browser.loading }
        try check(browser.items.map(\.name) == ["导入.txt"] && browser.message != nil,
                  "单项失败不影响其他文件并自动刷新")
        let firstCopy = try await FileService.copy(sub, to: secondary)
        let nextCopy = try await FileService.copy(sub, to: secondary)
        try check(firstCopy.lastPathComponent == sub.lastPathComponent && nextCopy.lastPathComponent == "Z 子目录 2", "文件夹重名")
        do {
            try await FileService.copy(primary, to: sub)
            throw Failure("允许了递归复制")
        } catch is CocoaError {
            try check(true, "拒绝将目录复制到自身的子目录")
        }

        browser.select(first)
        try await wait("选择首个书签") { !browser.loading }
        try fm.removeItem(at: primary)
        browser.reload()
        try await wait("已删除目录") { !browser.loading }
        try check(browser.unavailable && browser.items.isEmpty && !browser.canUseDirectory, "目录删除后显示失效状态并禁止写入")
        browser.remove(first)
        try await wait("移除失效书签") { !browser.loading }
        try check(browser.canUseDirectory && store.selectedID == second, "移除失效书签后自动切换")
        store.updateBookmark(second, data: Data([0, 1, 2]))
        browser.reload()
        try await wait("损坏书签") { !browser.loading }
        try check(browser.unavailable, "损坏书签可恢复")
        browser.remove(second)
        try check(store.folders.isEmpty && !browser.unavailable && browser.directory == nil, "移除最后一个书签")
        let bulk = folder.appendingPathComponent("批量", isDirectory: true)
        try fm.createDirectory(at: bulk, withIntermediateDirectories: false)
        for index in 0..<2000 {
            try Data().write(to: bulk.appendingPathComponent("Item-\(index).txt"))
        }
        await browser.pin(bulk)
        try await wait("大目录读取") { !browser.loading }
        browser.setSort(.name)
        try await wait("大目录重新排序") { !browser.loading }
        try check(browser.items.count == 2000 && browser.items.last?.name == "Item-1999.txt", "读取 2,000 项并自然排序")
        for query in ["Item", "Item-1", "Item-19", "item-1999"] { browser.query = query }
        try await wait("快速搜索") { browser.items.count == 1 }
        try check(browser.items.first?.name == "Item-1999.txt", "快速输入只保留最新的搜索结果")
        browser.query = "Item-"
        try await wait("全量结果") { !browser.search.running }
        try check(browser.search.count == 2000 && browser.search.scanned == 2000, "搜索完整返回 2,000 项，无截断")
        browser.configure { $0.reversed.toggle() }
        try await wait("反转搜索结果") { browser.search.groups.first?.results.first?.item.name == "Item-1999.txt" }
        try check(browser.search.count == 2000 && !browser.search.running, "搜索结果按书签偏好反转组内顺序")
        let trashSample = folder.appendingPathComponent("QuickFolderBar-\(UUID()).txt")
        try Data().write(to: trashSample)
        let trashed = try await FileService.trash(trashSample)
        try check(!fm.fileExists(atPath: trashSample.path), "将临时样本移到废纸篓")
        if let trashed, trashed.lastPathComponent == trashSample.lastPathComponent {
            try fm.removeItem(at: trashed)
        }
        try await checkPreferences(folder: folder)
        try await checkSearch(folder: folder)
        try await menuChecks(folder)
        print("全部自检通过。")
    }
}

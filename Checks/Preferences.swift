import AppKit
import FolderCore

extension Checks {
    static func checkPreferences(folder: URL) async throws {
        let defaults = UserDefaults.standard
        for key in ["folders", "selectedID", "sortMode"] { defaults.removeObject(forKey: key) }
        let store = FolderStore()
        let model = BrowserViewModel(store: store)
        defer { model.close() }
        for name in ["下载", "桌面", "文稿", "工作项目", "图片素材"] {
            let url = folder.appendingPathComponent(name, isDirectory: true)
            try fm.createDirectory(at: url, withIntermediateDirectories: false)
            await model.pin(url)
            try await wait("固定书签") { !model.loading }
        }
        guard let first = store.folders.first, let second = store.folders.dropFirst().first else {
            throw Failure("未创建书签")
        }
        let directory = folder.appendingPathComponent("下载", isDirectory: true)
        for name in ["工作", "图片", "设计", "项目资料"] {
            try fm.createDirectory(at: directory.appendingPathComponent(name), withIntermediateDirectories: false)
        }
        let names = ["产品报价.pdf", "会议记录.txt", "素材.zip", "合同.docx", "参考视频.mov", "销售统计.xlsx", "设计规范.pages"]
        for (index, name) in names.enumerated() {
            let file = directory.appendingPathComponent(name)
            try Data(repeating: 1, count: index + 1).write(to: file)
            try fm.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -Double(index + 1) * 44000)], ofItemAtPath: file.path)
        }
        let picture = directory.appendingPathComponent("应用图标.png")
        guard let image = Bundle.main.url(forResource: "TestImage", withExtension: "png") else {
            throw Failure("图标资源")
        }
        try fm.copyItem(at: image, to: picture)
        model.select(first.id)
        try await wait("打开下载") { !model.loading }
        try check(store.preferences == BrowserPreferences() && model.items.count == 12, "新书签默认采用图标、修改日期和文件夹置顶")
        guard let png = model.items.first(where: { $0.isImage }) else { throw Failure("图片识别") }
        var earlier = png
        earlier.lastOpenedDate = .distantPast
        var later = png
        later.lastOpenedDate = .distantFuture
        var preference = BrowserPreferences()
        preference.sort = .lastOpened
        try check(preference.precedes(later, earlier) && !preference.precedes(earlier, later),
                  "上次打开日期默认从新到旧")
        preference.reversed = true
        try check(preference.precedes(earlier, later), "上次打开日期反序")
        let preview = await ThumbnailService.shared.preview(for: png, scale: 2)
        try check(preview != nil, "Quick Look 图片缩略图")
        try await render(model, dark: false, fd: 5)
        try await render(model, dark: false, menu: true, fd: 6)
        model.configure { $0.display = .list }
        try await render(model, dark: true, fd: 7)
        try await render(model, dark: true, menu: true, fd: 8)
        let original = model.items
        var combinations = 0
        for mode in SortMode.allCases {
            for pin in [true, false] {
                for reverse in [true, false] {
                    model.configure { $0.sort = mode; $0.foldersFirst = pin; $0.reversed = reverse }
                    try await wait("组合排序") { !model.loading }
                    let values = model.items
                    guard Set(values.map(\.url)) == Set(original.map(\.url)),
                          !pin || values.prefix(4).allSatisfy(\.isDirectory),
                          !zip(values, values.dropFirst()).contains(where: { store.preferences.precedes($1, $0) })
                    else { throw Failure("排序异常 \(mode) \(pin) \(reverse)") }
                    combinations += 1
                }
            }
        }
        try check(combinations == 28, "七种排序与置顶、逆序共 28 种组合")
        model.configure { $0.foldersFirst = true; $0.sort = .size; $0.reversed = true }
        try await wait("按大小倒序") { !model.loading }
        try check(model.items[4].size == 1 && model.items.last?.url == picture, "逆序只反转组内顺序")
        let pending = directory.appendingPathComponent("稍后刷新.txt")
        try Data().write(to: pending)
        model.query = "录"
        model.setSort(.created)
        try await wait("变更排序后过滤") { !model.loading && model.items.count == 1 }
        try check(model.items.first?.name == "会议记录.txt" && model.query == "录", "变更排序后保留搜索")
        model.query = ""
        try check(model.items.count == 12, "排序不会重复读取磁盘")
        let persisted = store.preferences
        model.select(second.id)
        try await wait("切换偏好") { !model.loading }
        try check(store.preferences == BrowserPreferences(), "不同书签独立记忆")
        model.select(first.id)
        try await wait("恢复偏好") { !model.loading }
        try check(FolderStore().preferences == persisted && model.items.count == 13, "恢复视图、排序和置顶偏好")
    }
}

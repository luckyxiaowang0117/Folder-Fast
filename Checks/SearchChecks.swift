import AppKit
import Combine
import FolderCore
import FolderUI
import SwiftUI

extension Checks {
    static func checkSearch(folder: URL) async throws {
        let store = FolderStore()
        let model = BrowserViewModel(store: store)
        let search = model.search
        var preview: FileItem?
        func press(_ code: UInt16) -> Bool {
            guard let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
                timestamp: 0, windowNumber: 0, context: nil, characters: "", charactersIgnoringModifiers: "",
                isARepeat: false, keyCode: code) else { return false }
            return SearchShortcut.handle(event, browser: model, preview: Binding(get: { preview }, set: { preview = $0 }))
        }
        defer { model.close() }
        let root = folder.appendingPathComponent("工作资料", isDirectory: true)
        func directory(_ path: String) throws -> URL {
            let url = root.appendingPathComponent(path, isDirectory: true)
            try fm.createDirectory(at: url, withIntermediateDirectories: true)
            return url
        }
        @discardableResult
        func write(_ name: String, _ text: String = "") throws -> URL {
            let url = root.appendingPathComponent(name)
            try Data(text.utf8).write(to: url)
            return url
        }
        func find(_ keyword: String) async throws {
            model.query = keyword
            try await wait("检索 \(keyword)") { !model.loading && !search.running }
        }
        let deep = try directory("北区/2026/合同")
        _ = try directory("南区")
        _ = try directory("北区/产品设计")
        _ = try directory("产品文档")
        _ = try directory(".隐藏")
        _ = try directory("工具.app/Contents")
        try write(".隐藏/产品.txt", "不得出现")
        try write("工具.app/Contents/产品.txt", "不得出现")
        try write(".产品.txt", "不得出现")
        let outside = folder.appendingPathComponent("外部产品.txt")
        try Data("不得出现".utf8).write(to: outside)
        try fm.createSymbolicLink(at: root.appendingPathComponent("循环"), withDestinationURL: root)
        try fm.createSymbolicLink(at: root.appendingPathComponent("产品链接"), withDestinationURL: outside)
        let notes = try write("北区/2026/合同/会议速记.txt", "上午与设计组讨论了秋季产品发布计划，周三交付新版包装图。")
        try write("产品说明.md", "产品说明与交付日期")
        let invoice = try write("北区/2026/合同/产品报价.xlsx")
        try write("南区/产品报价.xlsx")
        let word = NSAttributedString(string: "采购合同复核与对账")
        let wordURL = root.appendingPathComponent("产品手册.docx")
        try word.data(from: NSRange(location: 0, length: word.length),
                      documentAttributes: [.documentType: NSAttributedString.DocumentType.officeOpenXML]).write(to: wordURL)
        try write("北区/2026/合同/内部.swift", "let code = \"Alpha\" // 修订后的说明\nlet flag = \"beta\"")
        try write("南区/说明.txt", String(repeating: "z", count: 65535) + "边界文字")
        try "多字节案例".data(using: .utf16)?.write(to: root.appendingPathComponent("南区/说明书.txt"))
        let pdf = root.appendingPathComponent("南区/归档.pdf")
        let view = NSTextView(frame: NSRect(x: 0, y: 0, width: 460, height: 130))
        view.string = "Delta catalog PaperSample"
        try view.dataWithPDF(inside: view.bounds).write(to: pdf)
        for filename in ["产品介绍.pptx", "产品包装.psd", "产品结构.dwg", "产品宣传.mov",
                         "产品配音.wav", "产品素材.zip", "产品参数.py", "产品安装包.dmg", "产品备份.qfbdata"] {
            try write(filename)
        }
        guard let logo = Bundle.main.url(forResource: "TestImage", withExtension: "png") else { throw Failure("图片样本") }
        try fm.copyItem(at: logo, to: root.appendingPathComponent("产品图标.png"))
        await model.pin(root)
        try await wait("搜索根目录") { !model.loading }
        let ordinary = model.items.map(\.url)
        model.configure { $0.display = .list; $0.sort = .name }
        try await wait("搜索排序准备") { !model.loading }
        model.query = "产品"
        try check(search.running && search.scanned == 0, "搜索防抖等待")
        try await wait("全目录搜索") { !search.running }
        try check(search.groups.map(\.id) == FileCategory.allCases, "全部 13 类按约定顺序展示")
        try check(search.count == 17 && Set(search.visible.map(\.id)).count == 17, "目录与正文合并去重，跳过包、链接和隐藏目录")
        try check(search.visible.first(where: { $0.id == notes })?.snippet?.contains("秋季产品") == true,
                  "正文命中并提取摘要")
        try check(search.visible.first(where: { $0.id == invoice })?.parentPath == "工作资料 / 北区 / 2026 / 合同",
                  "多层相对路径")
        try check(search.visible.filter { $0.item.name == "产品报价.xlsx" }.count == 2, "保留不同目录的同名文件")
        try await render(model, dark: false, fd: 9)
        model.configure { $0.display = .icons }
        try await render(model, dark: true, fd: 10)
        search.choose(.sheet)
        try check(search.visible.count == 2 && search.count == 17, "分类筛选与总数")
        try check(!press(49) && preview == nil, "未选择结果时允许输入空格")
        try check(press(125) && press(49) && preview?.url == search.selection, "方向键选择后空格预览")
        try check(press(53) && preview == nil && model.searching, "Esc 先关闭预览并保留搜索")
        let first = search.selection
        _ = press(125)
        try check(search.selection != first && search.selectedItem != nil, "键盘结果选择")
        search.toggle(.sheet)
        try check(search.visible.isEmpty && search.selection == nil, "折叠分组清除不可见选择")
        search.toggle(.sheet)
        search.choose(nil)
        model.setSearchScope(.names)
        try await wait("仅名称") { !search.running }
        try check(search.count == 16 && search.visible.allSatisfy(\.matchesName), "仅文件名称")
        model.setSearchScope(.contents)
        try await wait("仅正文") { !search.running }
        try check(Set(search.visible.map(\.item.name)) == ["会议速记.txt", "产品说明.md"], "仅正文与 Markdown")
        try check(FolderStore().searchScope == .contents, "搜索范围持久化")
        try await find("alPHa    BETA")
        try check(search.visible.first?.item.name == "内部.swift" && search.count == 1, "跨行多关键词与大小写")
        try await find("边界文字")
        try check(search.count == 1, "UTF-8 跨分块字符")
        try await find("多字节案例")
        try check(search.count == 1, "UTF-16 文本")
        try await find("papersaMple")
        try check(search.visible.first?.id == pdf, "PDFKit 文字检索")
        try await find("采购合同")
        try check(search.count == 1 && search.visible.first?.id == wordURL, "DOCX 跨分词中文短语")
        try await find("Delta catalog PaperSample")
        try check(search.count == 1 && search.visible.first?.id == pdf, "三个关键词共同匹配")
        try await find("不得出现")
        try check(search.count == 0, "排除外部和不可搜索路径")
        model.query = "产品"
        search.stop()
        try await Task.sleep(nanoseconds: 300_000_000)
        try check(search.stopped && !search.running && search.count == 0, "主动停止后丢弃迟到结果")
        model.setSearchScope(.all)
        try await find("产品 报价")
        try check(search.count == 2, "多关键词文件名")
        guard let hit = search.visible.first(where: { $0.id == invoice }) else { throw Failure("未命中报价") }
        model.locate(hit.item)
        try await wait("定位") { !model.loading }
        try check(model.locatedURL == invoice && model.directory == deep && !model.searching && model.navigationStack.count == 4,
                  "进入所在文件夹并定位原文件")
        try await find("产品")
        try check(search.count == 2 && search.visible.allSatisfy { $0.item.url.deletingLastPathComponent() == deep },
                  "子目录搜索不越过当前目录")
        try check(press(53) && model.query.isEmpty, "Esc 清除搜索")
        try check(model.directory == deep && model.items.count == 3, "清除搜索恢复当前目录")
        guard let rootID = store.selectedID else { throw Failure("书签 ID") }
        model.select(rootID)
        try await wait("返回根目录") { !model.loading }
        try await find("产品设计")
        try check(press(36) && !model.searching, "回车进入首个匹配的文件夹")
        try await wait("进入嵌套文件夹") { !model.loading }
        try check(model.navigationStack.map(\.lastPathComponent) == ["工作资料", "北区", "产品设计"], "直接打开嵌套目录时保留完整返回路径")
        model.goBack()
        try await wait("导航返回") { !model.loading }
        try check(model.directory?.lastPathComponent == "北区", "逐级返回父目录")
        model.select(rootID)
        try await wait("恢复目录") { !model.loading }
        model.query = "产品"
        model.query = ""
        try await Task.sleep(nanoseconds: 300_000_000)
        try check(Set(model.items.map(\.url)) == Set(ordinary) && search.groups.isEmpty, "快速清空时原目录列表保持完整")
        let token = search.$groups.first(where: { !$0.isEmpty }).sink { _ in search.stop() }
        try await find("产品")
        token.cancel()
        try await Task.sleep(nanoseconds: 300_000_000)
        try check(search.stopped && search.count == 16 && search.visible.allSatisfy(\.matchesName),
                  "扫描中停止保留已发布结果并取消正文检索")
        try write("南区/无效.pdf", "not a PDF")
        try await find("交付日期")
        try check(search.skipped >= 1 && search.count == 1, "损坏文件单独计数且不影响其他命中")
    }
}

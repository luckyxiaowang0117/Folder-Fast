import Foundation
import AppKit
@main
struct Probe {
    static func main() throws {
        let fm = FileManager.default
        guard let bridge = MenuBridge.shared else { throw CocoaError(.fileReadNoPermission) }
        let dir = fm.temporaryDirectory
        _ = NSApplication.shared
        try bridge.save(MenuSettings())
        let ext = FinderExtension()
        let sample = dir.appendingPathComponent("Example.txt")
        try Data("probe".utf8).write(to: sample)
        defer { try? fm.removeItem(at: sample) }
        let empty = ext.makeMenu(dir,[])
        precondition(empty.items.map(\.title) == ["新建文件","常用目录","拷贝路径","拷贝名称","取消隐藏"])
        print("PASS  访达空白区域菜单")
        let actual = ext.makeMenu(dir,[sample])
        precondition(actual.items.count == 9 && actual.items[0].submenu?.items.count == 14)
        precondition(actual.items[1].submenu?.items.last?.title == "选择其他应用…")
        print("PASS  访达单选文件与模板、打开方式子菜单")
        let multi = ext.makeMenu(dir,[sample,sample])
        precondition(multi.items.contains { $0.title == "拷贝路径（2 项）" })
        print("PASS  访达多选项目动态菜单")
        let token = try bridge.send(ActionRequest(.name,dir,[dir]))
        try Data(token.absoluteString.utf8).write(to:bridge.root.appendingPathComponent("token.txt"))
        print("PASS  独立沙盒进程创建共享请求")
    }
}

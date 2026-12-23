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
        // Like Finder, reconstruct the callback sender without the original object or target.
        func callback(_ row: NSMenuItem) -> NSMenuItem {
            let sender = NSMenuItem(title: row.title, action: row.action, keyEquivalent: "")
            sender.tag = row.tag
            precondition(sender.representedObject == nil)
            return sender
        }
        let name = callback(actual.items.first { $0.title == "拷贝名称" }!)
        let path = callback(multi.items.first { $0.title == "拷贝路径（2 项）" }!)
        precondition(ext.resolve(name)?.action == .name && ext.resolve(name)?.items == [sample])
        precondition(ext.resolve(path)?.action == .path && ext.resolve(path)?.items.count == 2)
        print("PASS  访达回传新菜单对象时仍能定位单选和多选指令")
        let template = callback(empty.items.first!.submenu!.items.first!)
        precondition(ext.resolve(template)?.choice?.id == "txt" && ext.resolve(template)?.items.isEmpty == true)
        print("PASS  空白区域的模板菜单保留当前目录与模板编号")
        let destination = actual.items.first { $0.title == "拷贝到" }!.submenu!.items.first { $0.submenu != nil }!
        let direct = ext.resolve(callback(destination.submenu!.items[0]))
        let browse = ext.resolve(callback(destination.submenu!.items[1]))
        precondition(direct?.action == .copy && direct?.choice?.url != nil &&
                     direct?.choice?.url == browse?.choice?.url && browse?.choice?.id == "browse")
        print("PASS  三级同名菜单正确区分目标目录和浏览操作")
        let stale = callback(actual.items.first { $0.title == "移动到" }!.submenu!.items.last!)
        precondition(ext.resolve(stale)?.action == .move)
        for _ in 0..<4 { _ = ext.makeMenu(dir,[]) }
        precondition(ext.resolve(stale) == nil && ext.resolve(NSMenuItem()) == nil)
        print("PASS  拒绝过期和未知指令，避免误操作新选择")
        let token = try bridge.send(ActionRequest(.name,dir,[dir]))
        try Data(token.absoluteString.utf8).write(to:bridge.root.appendingPathComponent("token.txt"))
        print("PASS  独立沙盒进程创建共享请求")
    }
}

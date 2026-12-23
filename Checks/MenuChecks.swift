import AppKit
import SwiftUI
import FolderCore
import FolderUI

extension Checks {
    static func menuChecks(_ root: URL) async throws {
        let dir = root.appendingPathComponent("操作测试",isDirectory:true)
        try fm.createDirectory(at:dir,withIntermediateDirectories:false)
        let settings = MenuSettings()
        try check(settings.order.count == 10 && settings.disabled.isEmpty,"十个菜单项默认开启")
        try check(!settings.available(.move,selection:[],readOnly:false,hidden:false) &&
                  settings.available(.restore,selection:[],readOnly:false,hidden:false),"目录空白处动态菜单")
        let f = dir.appendingPathComponent("报价 单.txt")
        try check(settings.available(.copy,selection:[f],readOnly:true,hidden:false) &&
                  !settings.available(.hide,selection:[f],readOnly:true,hidden:false),"只读卷可拷贝但不可隐藏")
        try check(settings.clipboard([f,dir],names:true) == "报价 单.txt\n操作测试","多选名称逐行拷贝")
        var custom = settings
        custom.pathStyle = .shell
        custom.includeExtension = false
        try check(custom.clipboard([f],names:true) == "报价 单" && custom.clipboard([f],names:false) == "'" + f.path + "'","扩展名与终端转义")
        custom.pathStyle = .file
        try check(custom.clipboard([f],names:false) == f.absoluteString,"文件 URL")
        guard let bridge = MenuBridge.shared else { throw Failure("无法访问测试 App Group") }
        let tokenFile = bridge.root.appendingPathComponent("token.txt")
        let token = try String(contentsOf:tokenFile,encoding:.utf8)
        try fm.removeItem(at:tokenFile)
        guard let url = URL(string:token), let sent = bridge.take(url) else { throw Failure("独立签名进程的请求未收到") }
        try check(sent.action == .name && sent.items == [sent.directory] && bridge.take(url) == nil,"共享容器跨进程指令只消费一次")
        try check(bridge.take(URL(string:"quickfolderbar://menu/other")!) == nil,"拒绝未签发的外部请求")
        custom.disabled.insert(.name)
        custom.order.reverse()
        try bridge.save(custom)
        try check(bridge.read() == custom, "菜单开关、排序与偏好持久化")
        let disks = DiskInfo.mounted()
        let monitored = DiskInfo.monitored(settings,disks:disks)
        try check(monitored.contains(where: { $0.path == "/" }),"沙盒可发现并注册本机卷")
        if fm.fileExists(atPath:"/Volumes/gutai") || disks.contains(where: { $0.url.path == "/Volumes/gutai" }) {
            try check(monitored.contains(where: { $0.path == "/Volumes/gutai" }),"沙盒可发现外置固定介质 gutai")
        }
        custom.automatic = false
        let remote = URL(fileURLWithPath:"/Volumes/TestVolume/Work",isDirectory:true)
        try check(!custom.covers(remote),"关闭自动识别后不接管其他外置目录")
        custom.roots = [remote]
        try check(custom.covers(remote.appendingPathComponent("Nested")),"单独授权的子目录仍可显示菜单")
        custom.finder = false
        try check(DiskInfo.monitored(custom,disks:disks).isEmpty,"关闭 Finder 菜单清空注册目录")
        for entry in settings.templates {
            let result = try MenuFiles.create(entry,in:dir,name:"试用")
            let contents = try Data(contentsOf:result)
            let office = ["docx","xlsx","pptx"].contains(entry.id)
            try check(result.pathExtension == entry.id && (!office || contents.starts(with:[0x50,0x4b])), "生成有效模板 " + entry.id)
        }
        try Data("工作样本".utf8).write(to:f)
        let template = MenuEntry("custom","自定义",f)
        let copy = try MenuFiles.create(template,in:dir,name:f.lastPathComponent)
        try check(try Data(contentsOf:copy) == Data(contentsOf:f) && copy != f,"自定义模板生成独立副本并处理重名")
        do {
            _ = try MenuFiles.create(template,in:dir,name:"../错误")
            throw Failure("越界文件名未阻止")
        } catch is MenuFailure { try check(true,"阻止新建时跨目录写入") }
        try MenuFiles.setHidden(true,at:f)
        let hidden = try MenuFiles.hidden(in:dir)
        let normal = try await FileService.read(dir)
        try check(hidden.map(\.lastPathComponent) == [f.lastPathComponent] && !normal.contains(where: { $0.name == f.lastPathComponent }),"隐藏后可在管理列表找到")
        try MenuFiles.setHidden(false,at:f)
        try check(try MenuFiles.hidden(in:dir).isEmpty,"恢复隐藏文件")
        let dest = dir.appendingPathComponent("目标",isDirectory:true)
        try fm.createDirectory(at:dest,withIntermediateDirectories:false)
        func progress() -> Progress { Progress(totalUnitCount:-1) }
        let target = try SafeTransfer.run(f,to:dest,move:false,conflict:.keep,progress:progress())!
        try check(try Data(contentsOf:target) == Data(contentsOf:f),"文件拷贝及内容校验")
        let duplicate = try SafeTransfer.run(f,to:dest,move:false,conflict:.keep,progress:progress())!
        try check(duplicate.lastPathComponent == "报价 单 2.txt","冲突时保留两者")
        try check(try SafeTransfer.run(f,to:dest,move:true,conflict:.skip,progress:progress()) == nil && MenuFiles.exists(f),"跳过重名时保留源文件")
        try Data("替换测试".utf8).write(to:f)
        try SafeTransfer.run(f,to:dest,move:false,conflict:.replace,progress:progress())
        try check(try Data(contentsOf:target) == Data(contentsOf:f),"校验后替换文件")
        let cancelled = progress()
        cancelled.cancel()
        do {
            try SafeTransfer.run(f,to:dest,move:true,conflict:.keep,progress:cancelled)
            throw Failure("已取消仍然执行")
        } catch is CancellationError { try check(MenuFiles.exists(f),"传输取消保留原件") }
        let moved = try SafeTransfer.run(f,to:dest,move:true,conflict:.keep,progress:progress())
        try check(moved != nil && !MenuFiles.exists(f),"同盘原生移动")
        do {
            try SafeTransfer.run(dir,to:dest,move:true,conflict:.keep,progress:progress())
            throw Failure("允许移入自身")
        } catch is MenuFailure { try check(true,"禁止移动目录到其子目录") }
        let changing = Progress(totalUnitCount:-1)
        let changingItem = dir.appendingPathComponent("中断测试.dat")
        try Data(repeating:42,count:16 * 1024 * 1024).write(to:changingItem)
        let observe = changing.observe(\.completedUnitCount,options:.new) { state,_ in
            if state.completedUnitCount > 0 { state.cancel() }
        }
        do {
            try SafeTransfer.run(changingItem,to:dest,move:false,conflict:.keep,progress:changing)
            throw Failure("未中止传输")
        } catch is CancellationError {
            let left = try fm.contentsOfDirectory(atPath:dest.path)
            try check(MenuFiles.exists(changingItem) && !left.contains(where: { $0.hasPrefix(".QuickFolderBar") || $0 == changingItem.lastPathComponent }),"传输中途取消清理暂存文件")
        }
        observe.invalidate()
        let center = MenuCenter.shared
        let model = BrowserViewModel(store:FolderStore())
        center.start(model)
        try await wait("设置载入") { bridge.read()?.home != nil }
        for (page,fd) in [(1,Int32(11)),(0,Int32(12)),(2,Int32(13))] {
            let view = SettingsCenterView(center:center,page:page)
            let host = NSHostingView(rootView:view)
            host.appearance = NSAppearance(named: page == 0 ? .darkAqua : .aqua)
            let window = NSWindow(contentRect:NSRect(x:0,y:0,width:820,height:650),styleMask:.borderless,backing:.buffered,defer:false)
            window.contentView = host
            try await Task.sleep(nanoseconds:250_000_000)
            host.layoutSubtreeIfNeeded()
            guard let rep = host.bitmapImageRepForCachingDisplay(in:host.bounds) else { throw Failure("设置窗口快照") }
            host.cacheDisplay(in:host.bounds,to:rep)
            if let data = rep.representation(using:.png,properties:[:]) {
                try FileHandle(fileDescriptor:fd,closeOnDealloc:false).write(contentsOf:data)
            }
            try check(host.bounds.width == 820 && host.bounds.height == 650,"设置中心页面 \(page) · 820 × 650 pt")
            window.contentView = nil
        }
        model.close()
    }
}

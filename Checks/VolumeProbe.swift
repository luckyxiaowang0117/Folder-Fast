#if VOLUME_PROBE
import Foundation
@main
struct VolumeProbe {
    static func main() throws {
        setbuf(stdout, nil)
        let fm = FileManager.default
        let dir = "QFB-volume-" + UUID().uuidString
        let a = fm.temporaryDirectory.appendingPathComponent(dir, isDirectory: true)
        let b = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true).appendingPathComponent(dir, isDirectory: true)
        try fm.createDirectory(at: a, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: a) }
        try fm.createDirectory(at: b, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: b) }
        let root = try b.resourceValues(forKeys: [.volumeURLKey]).volume!
        guard DiskInfo.mounted().contains(where: { $0.url.path == root.path && $0.external }),
              DiskInfo.monitored(MenuSettings(), disks: DiskInfo.mounted()).contains(root) else {
            throw MenuFailure("未识别到测试外置盘")
        }
        print("PASS  外置磁盘已纳入 Finder 注册范围", root.path)
        let file = a.appendingPathComponent("测试.txt")
        let data = Data(repeating: 65, count: 9_000_001)
        try data.write(to: file)
        let other = try SafeTransfer.run(file, to: b, move: false, conflict: .keep, progress: Progress(totalUnitCount: 0))!
        try MenuFiles.setHidden(true, at: other)
        precondition(tryHidden(b, other))
        try MenuFiles.setHidden(false, at: other)
        print("PASS  内置盘 → 外置盘复制、隐藏与恢复")
        let back = try SafeTransfer.run(other, to: a, move: true, conflict: .keep, progress: Progress(totalUnitCount: 0))!
        guard try Data(contentsOf: back) == data, !MenuFiles.exists(other) else { throw MenuFailure("跨盘移入失败") }
        print("PASS  外置盘 → 内置盘移动并保留重名文件")
        let folder = a.appendingPathComponent("嵌套")
        try fm.createDirectory(at: folder, withIntermediateDirectories: false)
        try fm.moveItem(at: back, to: folder.appendingPathComponent("内容.txt"))
        let dest = try SafeTransfer.run(folder, to: b, move: true, conflict: .keep, progress: Progress(totalUnitCount: 0))!
        guard try Data(contentsOf: dest.appendingPathComponent("内容.txt")) == data, !MenuFiles.exists(folder)
        else { throw MenuFailure("跨盘移出失败") }
        print("PASS  内置盘 → 外置盘目录移动及内容校验")
        let local = b.appendingPathComponent("本地.txt")
        try Data("新内容".utf8).write(to:local)
        let replacement = dest.appendingPathComponent("本地.txt")
        try Data("旧内容".utf8).write(to:replacement)
        try SafeTransfer.run(local,to:dest,move:false,conflict:.replace,progress:Progress(totalUnitCount:0))
        guard try Data(contentsOf:replacement) == Data(contentsOf:local) else { throw MenuFailure("替换失败") }
        let result = try SafeTransfer.run(local,to:dest,move:true,conflict:.keep,progress:Progress(totalUnitCount:0))
        guard let result, result != replacement, MenuFiles.exists(result), !MenuFiles.exists(local) else {
            throw MenuFailure("同盘移动失败")
        }
        print("PASS  外置盘同卷移动及重名替换")
    }
    static func tryHidden(_ parent: URL, _ file: URL) -> Bool {
        (try? MenuFiles.hidden(in: parent).contains(where: { $0.path == file.path })) == true
    }
}
#endif

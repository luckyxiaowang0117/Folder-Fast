import Foundation

package enum DisplayMode: String, Codable, Sendable {
    case icons, list
}

package enum SortMode: String, CaseIterable, Codable, Sendable {
    case name, modified, created, added, lastOpened, size, kind

    package var title: String {
        switch self {
        case .name: return "名称"
        case .modified: return "修改日期"
        case .created: return "创建日期"
        case .added: return "添加日期"
        case .lastOpened: return "上次打开日期"
        case .size: return "文件大小"
        case .kind: return "文件种类"
        }
    }
}

package struct BrowserPreferences: Codable, Equatable, Sendable {
    package var display: DisplayMode = .icons
    package var sort: SortMode = .modified
    package var foldersFirst = true
    package var reversed = false

    package init() {}

    package func precedes(_ a: FileItem, _ b: FileItem) -> Bool {
        if foldersFirst && a.isDirectory != b.isDirectory { return a.isDirectory }
        func byName() -> Bool {
            let order = a.name.localizedStandardCompare(b.name)
            if order == .orderedSame { return reversed ? a.name > b.name : a.name < b.name }
            return order == (reversed ? .orderedDescending : .orderedAscending)
        }
        // Unknown dates and directory sizes stay last in either direction.
        func descending<T: Comparable>(_ x: T?, _ y: T?) -> Bool {
            switch (x, y) {
            case (.none, .some): return false
            case (.some, .none): return true
            case (.some(let x), .some(let y)) where x != y: return reversed ? x < y : x > y
            default: return byName()
            }
        }
        switch sort {
        case .modified: return descending(a.modifiedDate, b.modifiedDate)
        case .created: return descending(a.createdDate, b.createdDate)
        case .added: return descending(a.addedDate, b.addedDate)
        case .lastOpened: return descending(a.lastOpenedDate, b.lastOpenedDate)
        case .size: return descending(a.isDirectory ? nil : a.size, b.isDirectory ? nil : b.size)
        case .kind:
            let order = a.kind.localizedStandardCompare(b.kind)
            if order != .orderedSame { return order == (reversed ? .orderedDescending : .orderedAscending) }
        case .name: break
        }
        return byName()
    }
}

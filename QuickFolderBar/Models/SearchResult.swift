import Foundation

package enum SearchScope: String, CaseIterable, Sendable {
    case all = "文件名称与内容", names = "仅文件名称", contents = "仅文件内容"
}

package struct SearchTerms: Sendable {
    package let words: [String]
    package init(_ input: String) {
        words = input.split(whereSeparator: \.isWhitespace).map(String.init)
    }

    package func matches(_ value: String) -> Bool {
        !words.isEmpty && words.allSatisfy { value.range(of: $0, options: .caseInsensitive) != nil }
    }
}

package struct SearchResult: Identifiable, Sendable {
    package var item: FileItem
    package let category: FileCategory
    package let parentPath: String
    package let snippet: String?
    package let fromIndex: Bool
    package var id: URL { item.url }
    package var matchesName: Bool { snippet == nil && !fromIndex }

    init(_ item: FileItem, root: URL, snippet: String? = nil, fromIndex: Bool = false) {
        self.item = item
        category = FileCategory.classify(item)
        let components = item.url.deletingLastPathComponent().pathComponents.dropFirst(root.pathComponents.count)
        parentPath = ([root.lastPathComponent] + components).joined(separator: " / ")
        self.snippet = snippet
        self.fromIndex = fromIndex
    }
}

package struct SearchGroup: Identifiable, Sendable {
    package let id: FileCategory
    package var results: [SearchResult]
}

struct SearchBatch: Sendable {
    var hits: [SearchResult] = []
    var scanned = 0
    var skipped = 0
    var checked = 0
    var indexUnavailable = false
}

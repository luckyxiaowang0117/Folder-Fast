import SwiftUI
import FolderCore

struct FileGridView: View {
    @ObservedObject var browser: BrowserViewModel
    let preview: (FileItem) -> Void
    let requestTrash: (FileItem) -> Void
    static let columns = Array(repeating: GridItem(.flexible(minimum: 0), spacing: 6), count: 8)

    var body: some View {
        LazyVGrid(columns: Self.columns, alignment: .center, spacing: 5) {
            ForEach(browser.items) { item in
                FileGridItemView(item: item, browser: browser, requestTrash: { requestTrash(item) }, selected: browser.selectedURLs.contains(item.url), preview: { preview(item) })
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
    }
}

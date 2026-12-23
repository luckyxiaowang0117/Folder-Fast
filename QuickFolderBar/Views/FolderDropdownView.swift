import SwiftUI
import FolderCore

struct FolderDropdownView: View {
    @ObservedObject var browser: BrowserViewModel
    @ObservedObject var store: FolderStore
    let dismiss: () -> Void
    @ViewState private var editing: UUID?
    @ViewState private var draft = ""
    @ViewState private var hovered: UUID?
    @FocusState private var focus: Bool

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button("所有书签", action: dismiss)
                    .font(.system(size: 13, weight: .medium))
                    .buttonStyle(.plain)
                    .keyboardShortcut(.cancelAction)
                    .help("收起书签")
                Spacer()
                IconButton(symbol: "plus", title: "添加文件夹", action: {
                    dismiss()
                    browser.chooseFolder()
                })
            }
            .padding(.leading, 7).padding(.trailing, 3).frame(height: 33)
            Divider()
            ScrollViewReader { proxy in
                ScrollView(.vertical, showsIndicators: store.folders.count > 8) {
                    VStack(spacing: 0) {
                        ForEach(store.folders) { folder in
                            row(folder).id(folder.id)
                        }
                    }
                }
                .frame(height: CGFloat(min(store.folders.count, 8)) * 32)
                .padding(.vertical, 4)
                .onAppear { if let id = store.selectedID { proxy.scrollTo(id) } }
                .onChange(of: store.folders.map(\.id)) { _ in
                    if let id = store.selectedID { proxy.scrollTo(id) }
                }
            }
            Divider()
            ViewOptionsBar(browser: browser, store: store)
        }
        .padding(.horizontal, 7).padding(.vertical, 5)
        .frame(width: 220)
        .background(.thickMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous)
            .strokeBorder(.primary.opacity(0.14), lineWidth: 0.7))
        .shadow(color: .black.opacity(0.21), radius: 13, y: 5)
        .onExitCommand {
            if editing != nil { editing = nil } else { dismiss() }
        }
    }

    private func row(_ folder: FolderBookmark) -> some View {
        let selected = store.selectedID == folder.id
        let highlighted = hovered == folder.id || editing == folder.id
        return HStack(spacing: 0) {
            if editing == folder.id {
                TextField("书签名称", text: $draft)
                    .textFieldStyle(.plain).focused($focus)
                    .onAppear { focus = true }
                    .onSubmit { save(folder) }
                    .onExitCommand { editing = nil }
                IconButton(symbol: "xmark", title: "取消", action: { editing = nil })
                IconButton(symbol: "checkmark", title: "保存", action: { save(folder) })
                    .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            } else {
                Button {
                    dismiss()
                    browser.select(folder.id)
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: folder.iconName).frame(width: 15)
                        Text(folder.name).lineLimit(1).truncationMode(.middle)
                        Spacer(minLength: 0)
                    }.frame(height: 31).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
                .help(folder.name)
                if selected || highlighted {
                    IconButton(symbol: "xmark", title: "移除书签", action: {
                        if store.folders.count == 1 { dismiss() }
                        browser.remove(folder.id)
                    })
                }
            }
        }
        .padding(.leading, 6).padding(.trailing, 4)
        .frame(height: 31)
        .background(.primary.opacity(highlighted ? 0.13 : selected ? 0.09 : 0),
                    in: RoundedRectangle(cornerRadius: 11))
        .frame(height: 32)
        .contentShape(Rectangle())
        .onHover { inside in
            if inside { hovered = folder.id } else if hovered == folder.id { hovered = nil }
        }
        .contextMenu {
            Button("重命名书签…") { draft = folder.name; editing = folder.id }
            Button("上移") { store.move(folder.id, by: -1) }.disabled(folder.sortOrder == 0)
            Button("下移") { store.move(folder.id, by: 1) }.disabled(folder.sortOrder == store.folders.count - 1)
            Divider()
            Button("在访达中显示") { dismiss(); browser.showBookmark(folder) }
            Button("移除书签", role: .destructive) {
                if store.folders.count == 1 { dismiss() }
                browser.remove(folder.id)
            }
        }
    }

    private func save(_ folder: FolderBookmark) {
        guard !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        store.rename(folder.id, to: draft)
        editing = nil
    }
}

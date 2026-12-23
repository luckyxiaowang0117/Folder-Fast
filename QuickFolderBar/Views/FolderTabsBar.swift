import SwiftUI
import FolderCore

struct IconButton: View {
    let symbol: String
    let title: String
    let action: () -> Void
    var destructive = false
    @ViewState private var hover = false
    @Environment(\.isEnabled) private var enabled

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(hover && destructive ? Color.red : Color.primary)
                .frame(width: 25, height: 25)
                .contentShape(Rectangle())
                .background(.primary.opacity(hover && enabled ? 0.09 : 0), in: RoundedRectangle(cornerRadius: 6))
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .accessibilityLabel(title)
        .help(title)
    }
}

struct FolderTabsBar: View {
    @ObservedObject var browser: BrowserViewModel
    @ObservedObject var store: FolderStore
    @ObservedObject private var login = MenuCenter.shared.login
    @ObservedObject private var center = MenuCenter.shared
    let showBookmarks: () -> Void
    let showAbout: () -> Void
    @ViewState private var hovering = false

    var body: some View {
        HStack(spacing: 8) {
            if let selected = store.selected {
                Button(action: showBookmarks) {
                    HStack(spacing: 7) {
                        Image(systemName: selected.iconName).font(.system(size: 15, weight: .medium))
                        Text(selected.name).lineLimit(1).truncationMode(.middle)
                        Image(systemName: "chevron.down").font(.system(size: 10, weight: .bold))
                            .foregroundStyle(.secondary)
                    }
                    .font(.system(size: 14, weight: .semibold))
                    .padding(.horizontal, 7).frame(height: 29)
                    .background(.primary.opacity(hovering ? 0.075 : 0), in: RoundedRectangle(cornerRadius: 12))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .onHover { hovering = $0 }
                .help("所有书签")
                .accessibilityLabel("所有书签，当前为\(selected.name)")
            } else {
                Text("QuickFolderBar").font(.headline).padding(.leading, 7)
            }
            Spacer(minLength: 0)
            if store.selected != nil {
                if browser.loading {
                    ProgressView().controlSize(.small).frame(width: 25)
                } else {
                    IconButton(symbol: "arrow.clockwise", title: "刷新", action: { browser.reload() })
                        .keyboardShortcut("r")
                }
            }
            Menu {
                Button("设置…") { center.showSettings() }.keyboardShortcut(",")
                Divider()
                Toggle("登录时启动", isOn: Binding(get: { login.enabled }, set: { enabled in
                    Task {
                        do { try await login.setEnabled(enabled) }
                        catch { browser.message = "无法更改登录项。\(error.localizedDescription)" }
                    }
                }))
                .disabled(login.changing)
                if login.needsApproval { Button("前往系统设置批准…", action: login.openSettings) }
                Divider()
                Button("关于 QuickFolderBar", action: showAbout)
                Button("退出 QuickFolderBar") { NSApp.terminate(nil) }
                    .disabled(browser.importing > 0 || center.transferring)
                    .keyboardShortcut("q")
            } label: {
                Image(systemName: "gearshape.fill").font(.system(size: 15))
                    .frame(width: 25, height: 25)
            }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            .help("设置").accessibilityLabel("设置")
        }
        .foregroundStyle(.primary)
        .frame(height: 30)
        .padding(.leading, 14).padding(.trailing, 20).padding(.top, 13).padding(.bottom, 7)
        .onAppear { login.refresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            login.refresh()
        }
    }
}

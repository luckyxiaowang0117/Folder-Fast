import SwiftUI
import FolderCore

struct EnhancedMenu: View {
    @ObservedObject private var center = MenuCenter.shared
    let directory: URL
    let selection: [URL]
    var fallback: (() -> Void)? = nil

    var body: some View {
        let settings = center.options
        if settings.panel {
            let readOnly = center.volume(for: directory)?.readOnly == true
            if !selection.isEmpty { Divider() }
            ForEach(settings.order) { action in
                let enabled = settings.available(action, selection: selection, readOnly: readOnly, hidden: false)
                if !settings.disabled.contains(action) && (enabled || settings.showDisabled) {
                    let choices = settings.choices(action, selection: selection)
                    if choices.isEmpty {
                        Button { center.perform(ActionRequest(action, directory, selection)) }
                        label: { title(action) }.disabled(!enabled)
                    } else {
                        Menu {
                            ForEach(choices) { option in
                                if action.usesFolder && option.online && option.url != nil {
                                    Menu(option.title) {
                                        Button(action == .favorite ? "打开此目录" : action.rawValue + "此处") {
                                            center.perform(ActionRequest(action,directory,selection,option))
                                        }
                                        Button(option.browse.title) {
                                            center.perform(ActionRequest(action,directory,selection,option.browse))
                                        }
                                    }
                                } else {
                                    Button(option.title + (option.online ? "" : " · 未连接")) {
                                        center.perform(ActionRequest(action, directory, selection, option))
                                    }.disabled(!option.online)
                                }
                            }
                        } label: { title(action) }.disabled(!enabled)
                    }
                }
            }
        } else if let fallback { Button("复制完整路径", action: fallback) }
    }

    @ViewBuilder private func title(_ action: MenuAction) -> some View {
        if center.options.icons { Label(action.rawValue, systemImage: action.symbol) }
        else { Text(action.rawValue) }
    }
}

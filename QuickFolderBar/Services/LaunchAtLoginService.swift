import ServiceManagement
import Combine

@MainActor
package final class LaunchAtLoginService: ObservableObject {
    @Published package private(set) var enabled = false
    @Published package private(set) var needsApproval = false
    @Published package private(set) var changing = false

    package init() { refresh() }

    package func refresh() {
        let status = SMAppService.mainApp.status
        needsApproval = status == .requiresApproval
        enabled = status == .enabled || needsApproval
    }

    package func setEnabled(_ value: Bool) async throws {
        guard !changing else { return }
        changing = true
        defer { refresh(); changing = false }
        if value {
            try SMAppService.mainApp.register()
        } else {
            try await SMAppService.mainApp.unregister()
        }
    }

    package func openSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }
}

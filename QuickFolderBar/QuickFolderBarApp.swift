import SwiftUI
import FolderCore
import FolderUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let browser = BrowserViewModel(store: FolderStore())
    func applicationDidFinishLaunching(_ notification: Notification) {
        MenuCenter.shared.start(browser)
    }
    func application(_ application: NSApplication, open urls: [URL]) {
        MenuCenter.shared.start(browser)
        for url in urls { MenuCenter.shared.receive(url) }
    }
    func applicationWillTerminate(_ notification: Notification) { browser.close() }
}

@main
struct QuickFolderBarApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    var body: some Scene {
        MenuBarExtra("QuickFolderBar", systemImage: "folder.badge.gearshape") {
            PopoverContentView(browser: delegate.browser, store: delegate.browser.store)
        }
        .menuBarExtraStyle(.window)
    }
}

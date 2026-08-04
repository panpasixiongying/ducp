import SwiftUI

@main
struct DucpApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        MenuBarExtra {
            MenuBarContentView(
                settingsStore: appDelegate.settingsStore,
                coordinator: appDelegate.coordinator,
                finderFolderActions: appDelegate.finderFolderActions,
                clipboardHistoryStore: appDelegate.clipboardHistoryStore,
                clipboard: appDelegate.clipboard,
                shortcutController: appDelegate.shortcutController
            )
        } label: {
            Image(systemName: "doc.on.doc")
        }
        .menuBarExtraStyle(.window)
    }
}

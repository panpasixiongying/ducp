import SwiftUI

@main
struct DucpApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        MenuBarExtra {
            MenuBarContentView(
                settingsStore: appDelegate.settingsStore,
                coordinator: appDelegate.coordinator
            )
        } label: {
            Image(systemName: "doc.on.doc")
        }
        .menuBarExtraStyle(.window)
    }
}

import SwiftUI

/// 三项设置的选择器。与 `MenuBarContentView` 共享同一个 `SettingsStore` 绑定，
/// 不展示剪贴板内容。
@MainActor
struct SettingsView: View {
    @ObservedObject var settingsStore: SettingsStore

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Picker("粘贴触发", selection: $settingsStore.settings.pasteTrigger) {
                Text("下次双击").tag(PasteTrigger.nextDoubleClick)
                Text("Shift + 双击").tag(PasteTrigger.shiftDoubleClick)
            }
            Picker("粘贴动作", selection: $settingsStore.settings.pasteAction) {
                Text("立即粘贴").tag(PasteAction.immediate)
                Text("确认后粘贴").tag(PasteAction.confirm)
            }
            Picker("文本策略", selection: $settingsStore.settings.textStrategy) {
                Text("关键内容").tag(TextStrategy.keyContent)
                Text("完整选区").tag(TextStrategy.entireSelection)
            }
        }
    }
}

import SwiftUI

/// 菜单栏窗口内容：启停切换、权限缺失提示、设置选择器和退出。
@MainActor
struct MenuBarContentView: View {
    @ObservedObject var settingsStore: SettingsStore
    @ObservedObject var coordinator: DucpCoordinator

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Toggle("启用 ducp", isOn: isEnabledBinding)
                .toggleStyle(.switch)

            if !coordinator.permissionsGranted {
                Button("打开系统设置…") {
                    coordinator.openPrivacySettings()
                }
            }

            Divider()

            SettingsView(settingsStore: settingsStore)

            Divider()

            Button("退出 ducp") {
                NSApplication.shared.terminate(nil)
            }
        }
        .padding(12)
        .frame(width: 260)
    }

    /// 切换控件反映协调器的实际运行状态；同时把用户的期望持久化到设置存储。
    private var isEnabledBinding: Binding<Bool> {
        Binding(
            get: { coordinator.status == .enabled },
            set: { newValue in
                settingsStore.settings.isEnabled = newValue
                if newValue {
                    do {
                        try coordinator.setEnabled(true)
                    } catch {
                        // 权限未全部授予：保持关闭，界面显示“打开系统设置”入口。
                        settingsStore.settings.isEnabled = false
                    }
                } else {
                    try? coordinator.setEnabled(false)
                }
            }
        )
    }
}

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

    /// 切换控件以持久化设置为单一事实来源：协调器在启停成功/失败、tap 被禁用、
    /// 进入登录/锁屏会话时同步写回 `settingsStore.settings.isEnabled`，因此开关
    /// 始终反映真实的持久化期望，不再依赖运行时状态的临时值。
    private var isEnabledBinding: Binding<Bool> {
        Binding(
            get: { settingsStore.settings.isEnabled },
            set: { newValue in
                if newValue {
                    do {
                        try coordinator.setEnabled(true)
                    } catch {
                        // 权限未全部授予或会话不安全：协调器已把 isEnabled 写回 false。
                    }
                } else {
                    try? coordinator.setEnabled(false)
                }
            }
        )
    }
}

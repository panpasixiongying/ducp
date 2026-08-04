import SwiftUI

/// 菜单栏窗口内容：启停切换、权限缺失提示、设置选择器和退出。
@MainActor
struct MenuBarContentView: View {
    private enum MenuPage: Equatable {
        case main
        case history
        case about
        case base64
    }

    @ObservedObject var settingsStore: SettingsStore
    @ObservedObject var coordinator: DucpCoordinator
    @ObservedObject var finderFolderActions: FinderFolderActions
    @ObservedObject var clipboardHistoryStore: ClipboardHistoryStore
    let clipboard: ClipboardClient
    let shortcutController: LocalShortcutController
    @State private var startIssue: DucpStartIssue?
    @State private var page: MenuPage = .main

    var body: some View {
        Group {
            switch page {
            case .main:
                mainContent
            case .history:
                ClipboardHistoryView(
                    store: clipboardHistoryStore,
                    onClose: { page = .main }
                )
            case .about:
                AboutView(onClose: { page = .main })
            case .base64:
                Base64CodecView(
                    clipboard: clipboard,
                    onClose: { page = .main }
                )
            }
        }
        .padding(12)
        .frame(width: page == .base64 ? 560 : 320)
        .onAppear {
            finderFolderActions.refresh()
            updateShortcutMonitoring()
        }
        .onDisappear {
            shortcutController.stop()
        }
        .onChange(of: page) { _, _ in
            updateShortcutMonitoring()
        }
        .onChange(of: settingsStore.settings.clipboardShortcut) { _, _ in
            updateShortcutMonitoring()
        }
    }

    private var mainContent: some View {
        VStack(alignment: .leading, spacing: 10) {
            Toggle("启用 ducp", isOn: isEnabledBinding)
                .toggleStyle(.switch)

            if let startIssue {
                Text(startIssue.message)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if !coordinator.permissionsGranted {
                VStack(alignment: .leading, spacing: 2) {
                    Text(coordinator.permissionStatus.accessibilityMessage)
                    Text(coordinator.permissionStatus.inputMonitoringMessage)
                }
                .font(.caption)
                .foregroundStyle(.secondary)

                Button("打开系统设置…") {
                    coordinator.openPrivacySettings()
                }
            }

            Divider()

            VStack(alignment: .leading, spacing: 6) {
                Text("Finder 操作")
                    .font(.headline)

                HStack(spacing: 8) {
                    Button("在终端打开") {
                        Task {
                            await finderFolderActions.openTerminal()
                        }
                    }
                    .disabled(finderFolderActions.currentFolderURL == nil)

                    Button("复制文件夹路径") {
                        finderFolderActions.copyPath()
                    }
                    .disabled(finderFolderActions.currentFolderURL == nil)
                }

                if let message = finderFolderActions.message {
                    Text(message)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("工具")
                    .font(.headline)

                Button {
                    page = .base64
                } label: {
                    Label("Base64 编解码", systemImage: "character.textbox")
                }
            }

            Button("剪贴板历史") {
                page = .history
            }

            Divider()

            SettingsView(
                settingsStore: settingsStore,
                shortcutController: shortcutController
            )

            Divider()

            Button("关于 ducp") {
                page = .about
            }

            Button("退出 ducp") {
                NSApplication.shared.terminate(nil)
            }
        }
    }

    private func updateShortcutMonitoring() {
        guard page == .main else {
            shortcutController.stop()
            return
        }

        shortcutController.start(shortcut: settingsStore.settings.clipboardShortcut) {
            page = .history
        }
    }

    /// 切换控件以持久化设置为单一事实来源：协调器在启停成功/失败、tap 被禁用、
    /// 进入登录/锁屏会话时同步写回 settingsStore.settings.isEnabled，因此开关
    /// 始终反映真实的持久化期望，不再依赖运行时状态的临时值。
    private var isEnabledBinding: Binding<Bool> {
        Binding(
            get: { settingsStore.settings.isEnabled },
            set: { newValue in
                if newValue {
                    startIssue = nil
                    do {
                        try coordinator.setEnabled(true)
                    } catch {
                        // 协调器已把 isEnabled 写回 false；保留具体原因，避免开关静默回弹。
                        let issue = DucpStartIssue(error: error)
                        startIssue = issue
                        if issue == .missingPermission {
                            coordinator.openPrivacySettings()
                        }
                    }
                } else {
                    startIssue = nil
                    try? coordinator.setEnabled(false)
                }
            }
        )
    }
}

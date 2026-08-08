import AppKit
import Combine
import SwiftUI

/// 应用生命周期入口：装配生产依赖、按保存的设置启动监听，并在确认模式下把
/// 紧凑的确认/取消控件定位到当前鼠标屏幕坐标。
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let settingsStore: SettingsStore
    let clipboard: ClipboardClient
    let coordinator: DucpCoordinator
    let finderFolderActions: FinderFolderActions
    let clipboardHistoryStore: ClipboardHistoryStore
    let shortcutController: LocalShortcutController
    private var confirmationPanel: NSPanel?
    private var cancellables = Set<AnyCancellable>()
    private var historyLifecycleStarted = false
    private var lastHistoryLimit: Int?

    override init() {
        let store = SettingsStore()
        let clipboardClient = SystemPasteboardClient()
        settingsStore = store
        clipboard = clipboardClient
        // 生产装配复用同一组权限 / 安全输入 / 会话安全客户端：协调器与复制/粘贴
        // 控制器共享同一个资格检查器与同一个运行时许可，确保判定与执行边界上的状态
        // 完全一致。协调器在监听启动成功后打开许可、停止/复位前关闭；控制器发送
        // 边界复核该许可，杜绝停止期间在途/排队的操作继续生成键盘事件。
        let permissions = MacPermissionClient()
        let secureInput = MacSecureInputClient()
        let sessionSecurity = MacSessionSecurityClient()
        let permit = RuntimeActionPermit()
        let eligibility = ActionEligibilityChecker(
            permissions: permissions,
            secureInput: secureInput,
            sessionSecurity: sessionSecurity,
            permit: permit
        )
        coordinator = DucpCoordinator(
            permissions: permissions,
            monitor: CGEventTapInputMonitor(secureInput: secureInput),
            copyController: SelectionCopyController(
                clipboard: SystemPasteboardClient(),
                poster: CGKeyboardEventPoster(),
                extractor: KeyContentExtractor(),
                eligibility: eligibility
            ),
            pasteController: PasteController(
                poster: CGKeyboardEventPoster(),
                eligibility: eligibility
            ),
            settingsStore: store,
            secureInput: secureInput,
            sessionSecurity: sessionSecurity,
            eligibility: eligibility,
            permit: permit
        )
        finderFolderActions = FinderFolderActions(
            provider: MacFinderFolderProvider(),
            terminal: MacTerminalOpener(),
            pathWriter: MacPathClipboardWriter()
        )
        clipboardHistoryStore = ClipboardHistoryStore(
            clipboard: clipboardClient,
            limit: store.settings.clipboardHistoryLimit
        )
        shortcutController = LocalShortcutController()
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        // 启动时按已保存设置尝试启用；权限未授予时保持关闭并提示。
        if settingsStore.settings.isEnabled {
            try? coordinator.setEnabled(true)
        }

        // 进入确认模式时在鼠标位置展示确认/取消面板；结束确认时收起。
        coordinator.$status
            .sink { [weak self] status in
                guard let self else { return }
                if status == .pendingConfirmation {
                    self.presentConfirmationPanel()
                } else {
                    self.dismissConfirmationPanel()
                }
            }
            .store(in: &cancellables)

        settingsStore.$settings
            .sink { [weak self] settings in
                guard let self, self.historyLifecycleStarted else { return }
                self.applyClipboardHistorySettings(settings)
            }
            .store(in: &cancellables)

        applyClipboardHistorySettings(settingsStore.settings)
        historyLifecycleStarted = true
    }

    func applicationWillTerminate(_ notification: Notification) {
        clipboardHistoryStore.stop()
        shortcutController.stop()
    }

    private func applyClipboardHistorySettings(_ settings: DucpSettings) {
        if lastHistoryLimit != settings.clipboardHistoryLimit {
            clipboardHistoryStore.setLimit(settings.clipboardHistoryLimit)
            lastHistoryLimit = settings.clipboardHistoryLimit
        }

        if settings.isClipboardHistoryEnabled {
            if !clipboardHistoryStore.isRunning {
                clipboardHistoryStore.start()
            }
        } else {
            clipboardHistoryStore.stop()
        }
    }

    // MARK: - 确认面板

    private func presentConfirmationPanel() {
        let panel: NSPanel
        if let existing = confirmationPanel {
            panel = existing
        } else {
            panel = NSPanel(
                contentRect: NSRect(x: 0, y: 0, width: 170, height: 44),
                styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered,
                defer: false
            )
            panel.level = .floating
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.hasShadow = true
            panel.isFloatingPanel = true
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            confirmationPanel = panel
        }

        let content = ConfirmationPanelView(
            onConfirm: { [weak self] in self?.coordinator.confirmPendingPaste() },
            onCancel: { [weak self] in self?.coordinator.cancelPendingPaste() }
        )
        panel.contentView = NSHostingView(rootView: content)
        let mouseLocation = NSEvent.mouseLocation
        if let visibleFrame = NSScreen.screens.first(where: { $0.frame.contains(mouseLocation) })?.visibleFrame
            ?? NSScreen.main?.visibleFrame {
            panel.setFrameOrigin(ConfirmationPanelPlacement.origin(
                requested: mouseLocation,
                panelSize: panel.frame.size,
                visibleFrame: visibleFrame
            ))
        } else {
            panel.setFrameOrigin(mouseLocation)
        }
        panel.orderFrontRegardless()
    }

    private func dismissConfirmationPanel() {
        confirmationPanel?.orderOut(nil)
        confirmationPanel = nil
    }
}

enum ConfirmationPanelPlacement {
    static func origin(requested: CGPoint, panelSize: CGSize, visibleFrame: CGRect) -> CGPoint {
        CGPoint(
            x: min(max(requested.x, visibleFrame.minX), max(visibleFrame.minX, visibleFrame.maxX - panelSize.width)),
            y: min(max(requested.y, visibleFrame.minY), max(visibleFrame.minY, visibleFrame.maxY - panelSize.height))
        )
    }
}

/// 确认粘贴/取消的紧凑控件，展示在鼠标所在屏幕坐标。
private struct ConfirmationPanelView: View {
    let onConfirm: @MainActor () -> Void
    let onCancel: @MainActor () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Button("粘贴") { onConfirm() }
            Button("取消") { onCancel() }
        }
        .padding(10)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
    }
}

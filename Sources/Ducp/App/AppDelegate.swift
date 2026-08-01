import AppKit
import Combine
import SwiftUI

/// 应用生命周期入口：装配生产依赖、按保存的设置启动监听，并在确认模式下把
/// 紧凑的确认/取消控件定位到当前鼠标屏幕坐标。
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let settingsStore: SettingsStore
    let coordinator: DucpCoordinator
    private var confirmationPanel: NSPanel?
    private var cancellables = Set<AnyCancellable>()

    override init() {
        let store = SettingsStore()
        settingsStore = store
        coordinator = DucpCoordinator(
            permissions: MacPermissionClient(),
            monitor: CGEventTapInputMonitor(secureInput: MacSecureInputClient()),
            copyController: SelectionCopyController(
                clipboard: SystemPasteboardClient(),
                poster: CGKeyboardEventPoster(),
                extractor: KeyContentExtractor()
            ),
            pasteController: PasteController(poster: CGKeyboardEventPoster()),
            settingsStore: store
        )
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
        panel.setFrameOrigin(NSEvent.mouseLocation)
        panel.orderFrontRegardless()
    }

    private func dismissConfirmationPanel() {
        confirmationPanel?.orderOut(nil)
        confirmationPanel = nil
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

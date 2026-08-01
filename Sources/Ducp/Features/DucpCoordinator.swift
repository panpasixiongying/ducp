import AppKit
import Combine
import Foundation

/// 菜单栏界面读取的协调器运行状态。
enum DucpStatus: Equatable {
    /// 未监听输入（初始、被禁用或权限不全）。
    case disabled
    /// 正在监听输入，自动复制与粘贴按设置生效。
    case enabled
    /// 一次确认模式的粘贴等待用户确认/取消。
    case pendingConfirmation
}

/// 启用失败时抛出的错误。权限未全部授予时 `setEnabled(true)` 抛出该错误。
enum DucpPermissionError: Error, Equatable {
    case missingPermission
}

/// 装配 Task 1-6 全部组件的协调器：启停全局监听、驱动手势判定、编排复制/粘贴/确认。
///
/// 所有可变的系统交互都通过注入的协议进行，核心逻辑不直接接触 `CGEventTap`、
/// `NSPasteboard`、`CGEvent` 或权限 API。设置从注入的 `SettingsStore` 实时读取，
/// 协调器不保存自己的设置副本。
@MainActor
final class DucpCoordinator: ObservableObject {
    /// UI 读取的运行状态。
    @Published private(set) var status: DucpStatus = .disabled

    /// 复制候选与双击粘贴之间的交互状态。协调器与手势判定共同推进；测试可直接
    /// 读取以观察复制成功后的状态武装。
    var interactionState = InteractionState.idle

    private let permissions: PermissionClient
    private let monitor: GlobalInputMonitoring
    private let copyController: SendableCopyController
    private let pasteController: Pasting
    private let settingsStore: SettingsStore
    private let secureInput: SecureInputClient
    private let doubleClickInterval: () -> TimeInterval

    /// 当前手势判定器。启用时按用户双击间隔重建；禁用时清空。
    private var classifier: GestureClassifier?

    init(
        permissions: PermissionClient,
        monitor: GlobalInputMonitoring,
        copyController: SelectionCopying,
        pasteController: Pasting,
        settingsStore: SettingsStore = SettingsStore(),
        secureInput: SecureInputClient = MacSecureInputClient(),
        doubleClickInterval: @escaping () -> TimeInterval = { NSEvent.doubleClickInterval }
    ) {
        self.permissions = permissions
        self.monitor = monitor
        self.copyController = SendableCopyController(controller: copyController)
        self.pasteController = pasteController
        self.settingsStore = settingsStore
        self.secureInput = secureInput
        self.doubleClickInterval = doubleClickInterval

        // 监听被系统禁用（并已自动重启一次）时通知 UI：回到未启用状态。
        monitor.onTapDisabled = { [weak self] in
            Task { @MainActor in
                self?.handleTapDisabled()
            }
        }
    }

    // MARK: - 启停

    func setEnabled(_ enabled: Bool) throws {
        if enabled {
            try startMonitor()
        } else {
            stopMonitor()
        }
    }

    /// 权限是否全部授予。UI 据此决定是否显示“打开系统设置”入口。
    var permissionsGranted: Bool {
        permissions.accessibilityGranted && permissions.inputMonitoringGranted
    }

    func openPrivacySettings() {
        permissions.openPrivacySettings()
    }

    private func startMonitor() throws {
        guard permissionsGranted else {
            status = .disabled
            throw DucpPermissionError.missingPermission
        }
        classifier = GestureClassifier(doubleClickInterval: doubleClickInterval())
        interactionState = .idle
        try monitor.start(makeEventHandler())
        status = .enabled
    }

    private func stopMonitor() {
        monitor.stop()
        classifier = nil
        interactionState = .idle
        status = .disabled
    }

    private func handleTapDisabled() {
        status = .disabled
    }

    // MARK: - 确认粘贴

    /// 用户确认粘贴：只有确认路径发送一次 `Cmd+V`，随后结束确认状态。
    func confirmPendingPaste() {
        guard status == .pendingConfirmation else { return }
        do {
            _ = try pasteController.confirmPaste()
        } catch {
            // 合成粘贴失败：事件已放行给目标应用，仅结束确认，不重复发送。
        }
        interactionState.resolveConfirmation(paste: true)
        status = .enabled
    }

    /// 用户取消粘贴：不发送任何键盘事件，直接结束确认状态。
    func cancelPendingPaste() {
        guard status == .pendingConfirmation else { return }
        pasteController.cancelPaste()
        interactionState.resolveConfirmation(paste: false)
        status = .enabled
    }

    // MARK: - 事件处理

    /// 事件 Tap 回调经主 RunLoop 投递（`CGEventTapInputMonitor` 把事件源加到主
    /// RunLoop），因此可以在主执行器上同步判定并返回“放行/吞掉”，无需在
    /// 回调线程持有可变的判定状态。
    private func makeEventHandler() -> (InputEvent) -> InputDisposition {
        { [weak self] event in
            guard let self else { return .pass }
            // 防御性检查：若事件 Tap 回调不在主线程，则不尝试同步判定，直接放行，
            // 避免 `assumeIsolated` 在非主线程触发 trap。
            guard Thread.isMainThread else { return .pass }
            return MainActor.assumeIsolated {
                self.handleInput(event)
            }
        }
    }

    private func handleInput(_ event: InputEvent) -> InputDisposition {
        // 安全输入（全局开启或可访问性焦点为安全文本框）：一律放行，不交给控制器。
        guard !secureInput.isSecureInputActive,
              !secureInput.isSecureTextElementFocused() else {
            return .pass
        }

        guard var classifier else { return .pass }
        let result = classifier.handle(event, settings: settingsStore.settings, state: &interactionState)
        self.classifier = classifier
        apply(result.outcome)
        return result.disposition
    }

    private func apply(_ outcome: GestureOutcome) {
        switch outcome {
        case .none:
            break

        case .copyCandidate:
            // 只有权限齐全且非安全输入时，才把复制候选交给复制控制器。
            guard permissionsGranted else { return }
            let strategy = settingsStore.settings.textStrategy
            Task { [weak self] in
                guard let self else { return }
                let result = await self.copyController.copySelection(strategy: strategy)
                if result == .copied {
                    self.interactionState.recordSuccessfulCopy(at: Date())
                }
            }

        case .paste:
            _ = try? pasteController.requestPaste(action: .immediate)

        case .showConfirmation:
            guard (try? pasteController.requestPaste(action: .confirm)) == .needsConfirmation else { return }
            interactionState.beginConfirmation()
            status = .pendingConfirmation
        }
    }
}

/// `SelectionCopying` 的 `@unchecked Sendable` 包装，供协调器从主执行器的 `Task`
/// 跨隔离发送调用。
///
/// `copySelection` 协议刻意保持非隔离（Task 5 设计：复制在离主执行器的上下文中轮询
/// 剪贴板 `changeCount`）。复制控制器本身无内部可变状态，其底层剪贴板/事件适配器
/// （`NSPasteboard`、`CGEvent`）线程安全，因此包装跨隔离发送是安全的。把非隔离调用
/// 收进盒子后，`@Sendable` 任务只需发送盒子（`@unchecked Sendable`），无需把非
/// `Sendable` 的协议存在类型发出去。
private struct SendableCopyController: @unchecked Sendable {
    let controller: SelectionCopying

    nonisolated func copySelection(strategy: TextStrategy) async -> CopyResult {
        await controller.copySelection(strategy: strategy)
    }
}

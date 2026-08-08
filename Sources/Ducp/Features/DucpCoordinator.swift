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

/// 启用失败时抛出的错误。权限未全部授予或会话处于不安全状态（登录/锁屏）时
/// `setEnabled(true)` 抛出对应错误。
enum DucpPermissionError: Error, Equatable {
    case missingPermission
    case unsafeSession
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
    private let generationCopyController: SendableGenerationCopyController?
    private let pasteController: Pasting
    private let settingsStore: SettingsStore
    private let secureInput: SecureInputClient
    private let sessionSecurity: SessionSecurityClient
    private let platform: CoordinatorPlatform
    private let eligibility: ActionEligibilityChecking

    /// 当前手势判定器。启用时按用户双击间隔重建；禁用时清空。
    private var classifier: GestureClassifier?

    /// 监听世代标识：每次成功启动 / 停止监听都递增。tap 禁用回调在发出时捕获
    /// 当前世代，主执行器上复核一致才真正停止监听，避免 stop/重新启用后仍执行的
    /// 陈旧回调停掉新监听。回调在 tap 事件源所在的主线程上运行，与主执行器的写
    /// 并发窗口一致，因此对非隔离世代字段的读写不会并发。
    nonisolated(unsafe) private var monitorGeneration = 0

    /// 运行时动作许可：监听成功启动后打开、停止/复位前关闭。与生产装配共享给
    /// 复制/粘贴控制器的资格检查器，是控制器发送边界上的最终活动复核。
    private let permit: RuntimeActionPermit
    /// 鼠标抬起后给来源应用完成选区处理的排序屏障。
    private let copyDelay: Duration
    /// 连续点击选词/选段的收敛窗口；默认跟随系统双击间隔，只复制最终选区。
    private let multiClickCopyDelay: Duration
    /// 轻点路径通过 AX 选区变化确认用户确实选中了文本。
    private let selectionSnapshotProvider: TextSelectionSnapshotProviding
    private var selectionBaseline: TextSelectionSnapshot?
    /// 每次新点击或明确复制候选都会递增，使上一点击排队中的 AX 检查失效。
    private var selectionCheckRevision = 0
    /// 每个连续点击复制候选都会递增，只在进入复制控制器前淘汰较早候选。
    private var multiClickRequestRevision = 0

    init(
        permissions: PermissionClient,
        monitor: GlobalInputMonitoring,
        copyController: SelectionCopying,
        pasteController: Pasting,
        settingsStore: SettingsStore = SettingsStore(),
        secureInput: SecureInputClient = MacSecureInputClient(),
        sessionSecurity: SessionSecurityClient = MacSessionSecurityClient(),
        platform: CoordinatorPlatform = AppKitCoordinatorPlatform(),
        eligibility: ActionEligibilityChecking? = nil,
        permit: RuntimeActionPermit? = nil,
        copyDelay: Duration = .milliseconds(150),
        multiClickCopyDelay: Duration? = nil,
        selectionSnapshotProvider: TextSelectionSnapshotProviding = MacTextSelectionSnapshotProvider()
    ) {
        self.permissions = permissions
        self.monitor = monitor
        self.copyController = SendableCopyController(controller: copyController)
        self.generationCopyController = (copyController as? GenerationBoundSelectionCopying)
            .map(SendableGenerationCopyController.init(controller:))
        self.pasteController = pasteController
        self.settingsStore = settingsStore
        self.secureInput = secureInput
        self.sessionSecurity = sessionSecurity
        self.platform = platform
        // 未显式注入资格检查器时，用同一组权限 / 安全输入 / 会话安全客户端与同一
        // 运行时许可构造，与生产装配（AppDelegate 注入同一实例）保持一致。
        let resolvedPermit = permit ?? RuntimeActionPermit()
        self.permit = resolvedPermit
        self.copyDelay = copyDelay
        let doubleClickMilliseconds = Int64((max(0, platform.doubleClickInterval) * 1_000).rounded(.up))
        self.multiClickCopyDelay = multiClickCopyDelay ?? .milliseconds(doubleClickMilliseconds)
        self.selectionSnapshotProvider = selectionSnapshotProvider
        self.eligibility = eligibility ?? ActionEligibilityChecker(
            permissions: permissions,
            secureInput: secureInput,
            sessionSecurity: sessionSecurity,
            permit: resolvedPermit
        )

        // 监听被系统禁用（并已自动重启一次）时通知 UI：fail-closed 完全停止监听。
        // 回调捕获发出时的监听世代，主执行器复核一致才生效，陈旧回调直接 no-op。
        monitor.onTapDisabled = { [weak self] in
            guard let self else { return }
            let generation = self.monitorGeneration
            Task { @MainActor in
                guard generation == self.monitorGeneration else { return }
                self.handleTapDisabled()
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
        permissionStatus.isGranted
    }

    /// 两项权限的即时状态，帮助用户定位开关失败原因。
    var permissionStatus: DucpPermissionStatus {
        DucpPermissionStatus(
            accessibilityGranted: permissions.accessibilityGranted,
            inputMonitoringGranted: permissions.inputMonitoringGranted
        )
    }

    func openPrivacySettings() {
        permissions.openPrivacySettings()
    }

    private func startMonitor() throws {
        guard permissionsGranted else {
            status = .disabled
            settingsStore.settings.isEnabled = false
            throw DucpPermissionError.missingPermission
        }
        // 登录 / 锁屏会话：fail-closed，不安装监听。
        guard !sessionSecurity.isUnsafeSession else {
            status = .disabled
            settingsStore.settings.isEnabled = false
            throw DucpPermissionError.unsafeSession
        }
        classifier = GestureClassifier(doubleClickInterval: platform.doubleClickInterval)
        interactionState = .idle
        do {
            try monitor.start(makeEventHandler())
        } catch {
            // 启动失败（如事件 Tap 创建失败）：fail-closed 复位全部状态并持久化关闭，
            // 然后原样向上抛出，绝不掩蔽错误。
            stopMonitor()
            throw error
        }
        monitorGeneration += 1
        permit.open(for: monitorGeneration)  // 仅在监听启动成功后打开当前世代许可
        status = .enabled
        settingsStore.settings.isEnabled = true
    }

    /// 停止监听并复位全部运行状态。持久化 `isEnabled` 同时写回 false，
    /// 使菜单栏切换（读取 `settingsStore.settings.isEnabled`）与运行时一致。
    /// 世代递增使任何排队中的旧 tap 禁用回调失效；运行时许可先关闭，杜绝在途
    /// 复制/粘贴操作继续生成键盘事件。
    private func stopMonitor() {
        permit.close()  // 停止/复位前先关闭运行时许可
        monitor.stop()
        classifier = nil
        selectionBaseline = nil
        selectionCheckRevision &+= 1
        multiClickRequestRevision &+= 1
        interactionState = .idle
        status = .disabled
        settingsStore.settings.isEnabled = false
        monitorGeneration += 1
    }

    /// 控制器在发送边界因资格复核失败而拒绝（返回 `.unavailable`）时：先无键盘事件地
    /// 结束任何待确认粘贴，再 fail-closed 停止监听（清空判定器与交互状态、状态置
    /// disabled、持久化 `isEnabled` 写回 false）。
    private func failClosedStop() {
        if status == .pendingConfirmation {
            pasteController.cancelPaste()
            interactionState.resolveConfirmation(paste: false)
        }
        classifier?.resetTransientHistory()
        stopMonitor()
    }

    /// tap 被系统禁用：fail-closed 完全停止监听并清空状态，与持久化设置一致。
    private func handleTapDisabled() {
        stopMonitor()
    }

    // MARK: - 确认粘贴

    /// 用户确认粘贴：只有确认路径发送一次 `Cmd+V`，随后结束确认状态。
    ///
    /// 确认等待期间若权限 / 安全状态变为不合格，则取消本次确认（不发任何事件）；
    /// 若已进入登录/锁屏会话则连带 fail-closed 停止监听。
    func confirmPendingPaste() {
        guard status == .pendingConfirmation else { return }
        guard eligibility.isEligible else {
            failClosedStop()
            return
        }
        do {
            let result = try pasteController.confirmPaste()
            if result == .unavailable {
                // 控制器发送边界复核失败：无键盘事件，fail-closed 停止监听。
                failClosedStop()
                return
            }
        } catch {
            // 合成粘贴失败：事件已放行给目标应用，仅结束确认，不重复发送。
        }
        interactionState.resolveConfirmation(paste: true)
        classifier?.resetTransientHistory()
        status = .enabled
    }

    /// 用户取消粘贴：不发送任何键盘事件，直接结束确认状态。
    func cancelPendingPaste() {
        guard status == .pendingConfirmation else { return }
        guard eligibility.isEligible else {
            failClosedStop()
            return
        }
        pasteController.cancelPaste()
        interactionState.resolveConfirmation(paste: false)
        classifier?.resetTransientHistory()
        status = .enabled
    }

    // MARK: - 事件处理

    /// 事件 Tap 回调经主 RunLoop 投递（`CGEventTapInputMonitor` 把事件源加到主
    /// RunLoop），因此可以在主执行器上同步判定并返回“放行/吞掉”，无需在
    /// 回调线程持有可变的判定状态。
    private func makeEventHandler() -> (InputEvent) -> InputDisposition {
        let platform = self.platform
        return { [weak self] event in
            guard let self else { return .pass }
            // 防御性检查：若事件 Tap 回调不在主线程，则不尝试同步判定，直接放行，
            // 避免 `assumeIsolated` 在非主线程触发 trap。
            guard platform.isMainThread else { return .pass }
            return MainActor.assumeIsolated {
                self.handleInput(event)
            }
        }
    }

    private func handleInput(_ event: InputEvent) -> InputDisposition {
        let baselineForMouseUp = event.kind == .mouseUp ? selectionBaseline : nil
        if event.kind == .mouseUp {
            selectionBaseline = nil
        }

        // 登录/锁屏会话：fail-closed 停止监听并放行事件，绝不复制/粘贴。
        if sessionSecurity.isUnsafeSession {
            stopMonitor()
            return .pass
        }

        // 全局安全输入：一律放行，不交给控制器。焦点查询明确为安全文本框时也放行；
        // AX 无法提供焦点信息时依赖全局安全输入检查，保持普通应用中的复制可用。
        guard !secureInput.isSecureInputActive else {
            return .pass
        }
        let focusState = secureInput.secureTextFocusState
        guard focusState != .secure else {
            return .pass
        }

        guard var classifier else { return .pass }
        if event.kind == .mouseDown {
            selectionCheckRevision &+= 1
            // Capture the selection before the source application receives this event.
            selectionBaseline = selectionSnapshotProvider.snapshot()
        }
        let result = classifier.handle(event, settings: settingsStore.settings, state: &interactionState)
        self.classifier = classifier
        if result.outcome == .copyCandidate {
            selectionCheckRevision &+= 1
        }
        if event.kind == .mouseUp,
           result.disposition == .pass,
           result.outcome == .none {
            scheduleTapSelectionCheck(
                from: baselineForMouseUp,
                generation: monitorGeneration,
                revision: selectionCheckRevision
            )
        }
        let candidateDelay = event.kind == .mouseUp && event.clickCount >= 2
            ? multiClickCopyDelay
            : nil
        apply(result.outcome, copyCandidateDelay: candidateDelay)
        return result.disposition
    }

    /// A tap-to-click can change the source app's selection without producing a
    /// `leftMouseDragged` event. Check the post-event AX selection after the same
    /// ordering delay used by the drag path, then reuse the normal copy pipeline.
    private func scheduleTapSelectionCheck(
        from baseline: TextSelectionSnapshot?,
        generation: Int,
        revision: Int
    ) {
        Task { [weak self] in
            guard let self else { return }
            try? await Task.sleep(for: self.copyDelay)
            guard generation == self.monitorGeneration,
                  revision == self.selectionCheckRevision,
                  self.status == .enabled,
                  self.eligibility.isEligible(for: generation),
                  let current = self.selectionSnapshotProvider.snapshot(),
                  current.isNewSelection(comparedTo: baseline) else {
                return
            }

            let strategy = self.settingsStore.settings.textStrategy
            self.enqueueCopyCandidate(generation: generation, strategy: strategy, delay: .zero)
        }
    }

    private func enqueueCopyCandidate(
        generation: Int,
        strategy: TextStrategy,
        delay: Duration,
        deduplicatePendingMultiClick: Bool = false
    ) {
        let requestRevision: Int?
        if deduplicatePendingMultiClick {
            multiClickRequestRevision &+= 1
            requestRevision = multiClickRequestRevision
        } else {
            requestRevision = nil
        }
        Task { [weak self] in
            guard let self else { return }
            // 排队中的陈旧复制任务（世代已变，或连续点击中已出现更新候选）不再
            // 交给复制控制器。任务一旦进入控制器，结果只按监听世代判定，不能被
            // 后续普通点击丢弃。
            guard generation == self.monitorGeneration,
                  requestRevision == nil || requestRevision == self.multiClickRequestRevision else { return }
            try? await Task.sleep(for: delay)
            guard generation == self.monitorGeneration,
                  requestRevision == nil || requestRevision == self.multiClickRequestRevision else { return }
            guard self.eligibility.isEligible(for: generation) else {
                self.failClosedStop()
                return
            }
            let result: CopyResult
            if let generationCopyController = self.generationCopyController {
                result = await generationCopyController.copySelection(
                    strategy: strategy,
                    expectedGeneration: generation
                )
            } else {
                result = await self.copyController.copySelection(strategy: strategy)
            }
            // 结果返回时世代已变：忽略结果，不改动新监听/状态。
            guard generation == self.monitorGeneration else { return }
            switch result {
            case .copied:
                self.interactionState.recordSuccessfulCopy(at: Date())
            case .unavailable:
                // 控制器发送边界复核失败：fail-closed 停止监听。
                self.failClosedStop()
            case .notCopied:
                break
            }
        }
    }

    private func apply(_ outcome: GestureOutcome, copyCandidateDelay: Duration? = nil) {
        switch outcome {
        case .none:
            break

        case .copyCandidate:
            // 边界复核：资格不成立（权限撤销、安全输入、锁屏、监听未活动）则不交给
            // 复制控制器；控制器发送 Cmd+C 前还会再做一次最终复核。
            let generation = monitorGeneration
            guard eligibility.isEligible(for: generation) else {
                failClosedStop()
                return
            }
            let strategy = settingsStore.settings.textStrategy
            enqueueCopyCandidate(
                generation: generation,
                strategy: strategy,
                delay: copyCandidateDelay ?? copyDelay,
                deduplicatePendingMultiClick: copyCandidateDelay != nil
            )

        case .paste:
            // 边界复核：每次生成的粘贴事件前都重新确认资格。
            guard eligibility.isEligible else {
                failClosedStop()
                return
            }
            let result = try? pasteController.requestPaste(action: .immediate)
            if result == .unavailable {
                // 控制器发送边界复核失败：fail-closed 停止监听。
                failClosedStop()
            }

        case .showConfirmation:
            guard eligibility.isEligible else {
                failClosedStop()
                return
            }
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

/// `GenerationBoundSelectionCopying` 的跨隔离包装。生产控制器通过该边界接收协调器
/// 捕获的监听世代；旧 `SelectionCopying` 替身仍走上面的兼容包装。
private struct SendableGenerationCopyController: @unchecked Sendable {
    let controller: GenerationBoundSelectionCopying

    nonisolated func copySelection(strategy: TextStrategy, expectedGeneration: Int) async -> CopyResult {
        await controller.copySelection(strategy: strategy, expectedGeneration: expectedGeneration)
    }
}

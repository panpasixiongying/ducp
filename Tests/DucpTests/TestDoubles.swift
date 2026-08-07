import Foundation
@testable import Ducp

/// Task 4 测试替身：可编程的剪贴板。Task 5 复用同一替身驱动控制器测试。
final class FakeClipboard: ClipboardClient {
    var changeCount: Int
    var payloadKind: ClipboardPayloadKind
    var text: String?
    private(set) var replacedText: String?
    private(set) var writtenPlainText: String?

    init(changeCount: Int, payloadKind: ClipboardPayloadKind, text: String?) {
        self.changeCount = changeCount
        self.payloadKind = payloadKind
        self.text = text
    }

    var canReplaceTextRepresentations: Bool { payloadKind == .textOnly }
    func plainText() -> String? { text }
    func writePlainText(_ text: String) {
        writtenPlainText = text
        self.text = text
        changeCount += 1
    }
    @discardableResult
    func replaceTextRepresentations(with text: String) -> Bool {
        // 与 SystemPasteboardClient 的 fail-closed 语义一致：非文本载荷绝不改写。
        guard payloadKind == .textOnly else { return false }
        replacedText = text
        self.text = text
        return true
    }
}

/// Task 4 测试替身：可编程的键盘事件发送器。
final class FakeKeyboardPoster: KeyboardEventPosting {
    var copyCount = 0
    var pasteCount = 0
    var onCopy: (() -> Void)?

    init(onCopy: (() -> Void)? = nil) { self.onCopy = onCopy }
    func postCopy() throws { copyCount += 1; onCopy?() }
    func postPaste() throws { pasteCount += 1 }
}

/// Task 6 测试替身：可编程的安全输入客户端。
final class FakeSecureInput: SecureInputClient {
    var isSecureInputActive: Bool
    var secureTextFocusState: SecureTextFocusState

    init(active: Bool, focusState: SecureTextFocusState = .notSecure) {
        self.isSecureInputActive = active
        self.secureTextFocusState = focusState
    }
}

final class FakeTextSelectionSnapshotProvider: TextSelectionSnapshotProviding {
    private var snapshots: [TextSelectionSnapshot?]

    init(_ snapshots: [TextSelectionSnapshot?]) {
        self.snapshots = snapshots
    }

    func snapshot() -> TextSelectionSnapshot? {
        guard !snapshots.isEmpty else { return nil }
        if snapshots.count == 1 { return snapshots[0] }
        return snapshots.removeFirst()
    }
}

/// Task 6 测试替身：可编程的全局输入监听。完整符合 `GlobalInputMonitoring`，
/// 含 `onTapDisabled`，供协调器（Task 7）启停与禁用通知测试使用。
final class FakeInputMonitor: GlobalInputMonitoring {
    private(set) var startCount = 0
    private(set) var stopCount = 0
    var onTapDisabled: (() -> Void)?
    private(set) var handler: ((InputEvent) -> InputDisposition)?

    func start(_ handler: @escaping (InputEvent) -> InputDisposition) throws {
        startCount += 1
        self.handler = handler
    }

    func stop() {
        stopCount += 1
        handler = nil
    }

    func dispatch(_ event: InputEvent) -> InputDisposition {
        handler?(event) ?? .pass
    }
}

/// Task 7 测试替身：可编程的复制控制器。记录调用过的文本策略，便于断言
/// 协调器只把复制候选交给复制控制器。
final class FakeCopyController: SelectionCopying {
    var result: CopyResult
    private(set) var strategies: [TextStrategy] = []
    var onCopy: (() -> Void)?

    init(result: CopyResult) { self.result = result }

    func copySelection(strategy: TextStrategy) async -> CopyResult {
        strategies.append(strategy)
        onCopy?()
        return result
    }
}

/// Task 7 fix round 4 测试替身：同时实现旧复制协议与世代感知协议，用于验证协调器
/// 对支持该边界的生产控制器调用带世代的复制操作，而不会退回旧路径。
final class GenerationAwareFakeCopyController: SelectionCopying, GenerationBoundSelectionCopying {
    private(set) var legacyCallCount = 0
    private(set) var expectedGenerations: [Int] = []
    var result: CopyResult = .copied

    func copySelection(strategy: TextStrategy) async -> CopyResult {
        legacyCallCount += 1
        return result
    }

    func copySelection(strategy: TextStrategy, expectedGeneration: Int) async -> CopyResult {
        expectedGenerations.append(expectedGeneration)
        return result
    }
}

/// Task 7 测试替身：可编程的粘贴控制器。确认模式不立即发送，只在
/// `confirmPaste()` 时发送一次。
final class FakePasteController: Pasting {
    var pasteCount = 0
    func requestPaste(action: PasteAction) throws -> PasteResult {
        if action == .confirm { return .needsConfirmation }
        return try confirmPaste()
    }
    func confirmPaste() throws -> PasteResult { pasteCount += 1; return .posted }
    func cancelPaste() {}
}

/// Task 7 测试替身：可编程的权限客户端。属性可变，便于测试判定与执行之间
/// 权限被撤销的过渡场景。
final class FakePermissions: PermissionClient {
    var accessibilityGranted: Bool
    var inputMonitoringGranted: Bool
    init(accessibility: Bool, inputMonitoring: Bool) {
        accessibilityGranted = accessibility
        inputMonitoringGranted = inputMonitoring
    }
    func openPrivacySettings() {}
}

/// Task 7 fix 测试替身：可编程的会话安全客户端。
final class FakeSessionSecurity: SessionSecurityClient {
    var isUnsafeSession: Bool
    init(isUnsafeSession: Bool = false) {
        self.isUnsafeSession = isUnsafeSession
    }
}

/// Task 7 fix 测试替身：可编程的资格检查器。协调器与控制器共享同一个实例，
/// 翻转变量的值即可模拟权限 / 安全状态在判定与执行之间变化。
final class FakeEligibility: ActionEligibilityChecking {
    var isEligible: Bool
    init(isEligible: Bool = true) {
        self.isEligible = isEligible
    }
}

/// Task 7 fix round 2 测试替身：按调用顺序返回预置结果的资格检查器。
///
/// 用于确定性模拟“协调器判定时合格、控制器发送边界复核时已不合格”的过渡：
/// 协调器先消费第一个值，控制器后消费下一个值，从而无需依赖异步时序翻转状态。
final class SequencedEligibility: ActionEligibilityChecking {
    private var values: [Bool]
    private let fallback: Bool
    private(set) var callCount = 0

    init(_ values: [Bool], fallback: Bool = true) {
        self.values = values
        self.fallback = fallback
    }

    var isEligible: Bool {
        defer { callCount += 1 }
        guard !values.isEmpty else { return fallback }
        return values.removeFirst()
    }
}

/// Task 7 fix round 2 测试替身：`monitor.start` 必然抛错的输入监听，用于验证
/// 启动失败时协调器复位状态、持久化关闭并原样重抛错误。
final class ThrowingInputMonitor: GlobalInputMonitoring {
    private(set) var startCount = 0
    private(set) var stopCount = 0
    var onTapDisabled: (() -> Void)?

    func start(_ handler: @escaping (InputEvent) -> InputDisposition) throws {
        startCount += 1
        throw InputMonitorError.tapCreationFailed
    }

    func stop() {
        stopCount += 1
    }
}

/// Task 7 fix 测试替身：可编程的协调器平台。
final class FakeCoordinatorPlatform: CoordinatorPlatform {
    var doubleClickInterval: TimeInterval
    var isMainThread: Bool
    var foregroundApplicationState: ForegroundApplicationState
    init(
        doubleClickInterval: TimeInterval = 0.5,
        isMainThread: Bool = true,
        foregroundApplicationState: ForegroundApplicationState = .unavailable
    ) {
        self.doubleClickInterval = doubleClickInterval
        self.isMainThread = isMainThread
        self.foregroundApplicationState = foregroundApplicationState
    }
}

/// Task 7 fix round 3 测试替身：可挂起的复制控制器。
///
/// `copySelection` 启动后停在挂起状态（不立即返回），由测试通过 `releasePending()`
/// 释放并返回预置结果。用于确定性验证旧世代（stop/重新启用后）的复制结果被协调器
/// 忽略：既不武装下一次双击粘贴，也不 fail-close 新监听。不使用任何 sleep 等待，
/// 释放时机完全由测试控制。
final class GatedCopyController: SelectionCopying {
    private(set) var strategies: [TextStrategy] = []
    private(set) var startedCount = 0
    private var continuations: [CheckedContinuation<CopyResult, Never>] = []
    var result: CopyResult = .copied

    func copySelection(strategy: TextStrategy) async -> CopyResult {
        strategies.append(strategy)
        startedCount += 1
        return await withCheckedContinuation { continuations.append($0) }
    }

    /// 释放所有挂起的复制操作，返回 `result`。
    func releasePending() {
        let pending = continuations
        continuations.removeAll()
        for continuation in pending {
            continuation.resume(returning: result)
        }
    }
}

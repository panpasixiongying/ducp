import XCTest
@testable import Ducp

/// Task 5 复制控制器测试替身：postCopy 必然失败，用于断言 `.unavailable`。
private final class FailingKeyboardPoster: KeyboardEventPosting {
    func postCopy() throws { throw KeyboardEventPostingError.eventCreationFailed }
    func postPaste() throws { throw KeyboardEventPostingError.eventCreationFailed }
}

/// Task 5 复制控制器测试替身：在控制器读取选区文本时推进 changeCount，
/// 模拟复制成功后、改写前的并发剪贴板变更，验证改写前的 fail-closed 复核。
private final class ConcurrentWriteFakeClipboard: ClipboardClient {
    var changeCount: Int
    var payloadKind: ClipboardPayloadKind
    var text: String?
    private(set) var replacedText: String?
    private var simulatedWrite = false

    init(changeCount: Int, payloadKind: ClipboardPayloadKind, text: String?) {
        self.changeCount = changeCount
        self.payloadKind = payloadKind
        self.text = text
    }

    var canReplaceTextRepresentations: Bool { payloadKind == .textOnly }
    func plainText() -> String? {
        // 读取即代表另一个进程在复制之后写入剪贴板（changeCount 推进）。
        let original = text
        changeCount += 1
        if !simulatedWrite {
            simulatedWrite = true
            text = "replacement"
        }
        return original
    }
    @discardableResult
    func replaceTextRepresentations(with text: String) -> Bool {
        guard payloadKind == .textOnly else { return false }
        replacedText = text
        self.text = text
        return true
    }
}

private final class BlockingCopyPoster: KeyboardEventPosting, @unchecked Sendable {
    private let started = LockedFlag()
    private let release = DispatchSemaphore(value: 0)
    private let onCopyStart: () -> Void
    private(set) var copyCount = 0

    init(onCopyStart: @escaping () -> Void = {}) {
        self.onCopyStart = onCopyStart
    }

    func postCopy() throws {
        copyCount += 1
        onCopyStart()
        started.set()
        release.wait()
    }

    func postPaste() throws {}

    func waitUntilStarted() async {
        while !started.isSet {
            await Task.yield()
        }
    }

    func releasePost() {
        release.signal()
    }
}

private final class ClipboardAccessTrackingFake: ClipboardClient {
    var changeCountValue: Int
    var payloadKindValue: ClipboardPayloadKind
    var textValue: String?
    private(set) var changeCountReadCount = 0
    private(set) var payloadKindReadCount = 0
    private(set) var plainTextReadCount = 0
    private(set) var replacementCount = 0

    init(changeCount: Int, payloadKind: ClipboardPayloadKind, text: String?) {
        changeCountValue = changeCount
        payloadKindValue = payloadKind
        textValue = text
    }

    var changeCount: Int {
        changeCountReadCount += 1
        return changeCountValue
    }

    var payloadKind: ClipboardPayloadKind {
        payloadKindReadCount += 1
        return payloadKindValue
    }

    var canReplaceTextRepresentations: Bool { payloadKindValue == .textOnly }

    func plainText() -> String? {
        plainTextReadCount += 1
        return textValue
    }

    @discardableResult
    func replaceTextRepresentations(with text: String) -> Bool {
        replacementCount += 1
        textValue = text
        return true
    }
}

private final class LockedFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false

    var isSet: Bool {
        lock.lock()
        defer { lock.unlock() }
        return value
    }

    func set() {
        lock.lock()
        value = true
        lock.unlock()
    }
}

private final class SendableCopyOperation: @unchecked Sendable {
    private let controller: SelectionCopyController

    init(controller: SelectionCopyController) {
        self.controller = controller
    }

    func run(expectedGeneration: Int) async -> CopyResult {
        await controller.copySelection(strategy: .keyContent, expectedGeneration: expectedGeneration)
    }
}

final class SelectionCopyControllerTests: XCTestCase {
    func testCopyArmsStateOnlyWhenChangeCountChanges() async {
        let text = String(repeating: "这是不会被提取的说明文字。", count: 12) + "\nKey: ducp"
        let clipboard = FakeClipboard(changeCount: 4, payloadKind: .textOnly, text: text)
        let poster = FakeKeyboardPoster { clipboard.changeCount = 5 }
        let controller = SelectionCopyController(clipboard: clipboard, poster: poster, extractor: .init(),
            eligibility: FakeEligibility())

        let result = await controller.copySelection(strategy: .keyContent)

        XCTAssertEqual(result, .copied)
        XCTAssertEqual(clipboard.replacedText, "ducp")
    }

    func testUnchangedClipboardDoesNotReportCopySuccess() async {
        let controller = SelectionCopyController(
            clipboard: FakeClipboard(changeCount: 4, payloadKind: .empty, text: nil),
            poster: FakeKeyboardPoster(),
            extractor: .init(),
            eligibility: FakeEligibility()
        )

        let result = await controller.copySelection(strategy: .keyContent)
        XCTAssertEqual(result, .notCopied)
    }

    func testNonTextClipboardIsNotRewrittenAfterCopy() async {
        let clipboard = FakeClipboard(changeCount: 1, payloadKind: .containsNonText, text: "Key: ducp")
        let poster = FakeKeyboardPoster { clipboard.changeCount = 2 }
        let controller = SelectionCopyController(clipboard: clipboard, poster: poster, extractor: .init(),
            eligibility: FakeEligibility())

        let result = await controller.copySelection(strategy: .keyContent)
        XCTAssertEqual(result, .copied)
        XCTAssertNil(clipboard.replacedText)
    }

    func testCopyFailureReturnsUnavailable() async {
        let controller = SelectionCopyController(
            clipboard: FakeClipboard(changeCount: 0, payloadKind: .empty, text: nil),
            poster: FailingKeyboardPoster(),
            extractor: .init(),
            eligibility: FakeEligibility()
        )

        let result = await controller.copySelection(strategy: .keyContent)
        XCTAssertEqual(result, .unavailable)
    }

    func testCopyWithoutExtractorMatchDoesNotRewrite() async {
        let text = String(repeating: "没有明确字段的完整句子。", count: 20)
        let clipboard = FakeClipboard(changeCount: 1, payloadKind: .textOnly, text: text)
        let poster = FakeKeyboardPoster { clipboard.changeCount = 2 }
        let controller = SelectionCopyController(clipboard: clipboard, poster: poster, extractor: .init(),
            eligibility: FakeEligibility())

        let result = await controller.copySelection(strategy: .keyContent)
        XCTAssertEqual(result, .copied)
        XCTAssertNil(clipboard.replacedText)
        XCTAssertEqual(clipboard.plainText(), text)
    }

    func testEntireSelectionStrategyDoesNotRewrite() async {
        let text = String(repeating: "这是不会被提取的说明文字。", count: 12) + "\nKey: ducp"
        let clipboard = FakeClipboard(changeCount: 1, payloadKind: .textOnly, text: text)
        let poster = FakeKeyboardPoster { clipboard.changeCount = 2 }
        let controller = SelectionCopyController(clipboard: clipboard, poster: poster, extractor: .init(),
            eligibility: FakeEligibility())

        let result = await controller.copySelection(strategy: .entireSelection)
        XCTAssertEqual(result, .copied)
        XCTAssertNil(clipboard.replacedText)
    }

    func testConcurrentChangeBeforeRewriteSkipsRewrite() async {
        let text = String(repeating: "这是不会被提取的说明文字。", count: 12) + "\nKey: ducp"
        let clipboard = ConcurrentWriteFakeClipboard(changeCount: 4, payloadKind: .textOnly, text: text)
        let poster = FakeKeyboardPoster { clipboard.changeCount = 5 }
        let controller = SelectionCopyController(clipboard: clipboard, poster: poster, extractor: .init(),
            eligibility: FakeEligibility())

        let result = await controller.copySelection(strategy: .keyContent)

        XCTAssertEqual(result, .notCopied)
        XCTAssertNil(clipboard.replacedText)
        XCTAssertEqual(clipboard.text, "replacement")
    }

    // MARK: - 资格边界

    func testCopyDoesNotPostWhenIneligible() async {
        let clipboard = FakeClipboard(changeCount: 4, payloadKind: .empty, text: nil)
        let poster = FakeKeyboardPoster()
        let controller = SelectionCopyController(
            clipboard: clipboard,
            poster: poster,
            extractor: .init(),
            eligibility: FakeEligibility(isEligible: false)
        )

        let result = await controller.copySelection(strategy: .keyContent)

        XCTAssertEqual(result, .unavailable)
        XCTAssertEqual(poster.copyCount, 0)
    }

    func testCopyStopsClipboardAccessWhenEligibilityChangesAfterPosting() async {
        let eligibility = FakeEligibility()
        let clipboard = ClipboardAccessTrackingFake(
            changeCount: 4,
            payloadKind: .textOnly,
            text: "Key: ducp"
        )
        let poster = FakeKeyboardPoster { eligibility.isEligible = false }
        let controller = SelectionCopyController(
            clipboard: clipboard,
            poster: poster,
            extractor: .init(),
            eligibility: eligibility
        )

        let result = await controller.copySelection(strategy: .keyContent)

        XCTAssertEqual(result, .unavailable)
        XCTAssertEqual(clipboard.changeCountReadCount, 1)
        XCTAssertEqual(clipboard.payloadKindReadCount, 0)
        XCTAssertEqual(clipboard.plainTextReadCount, 0)
        XCTAssertEqual(clipboard.replacementCount, 0)
    }

    func testCopyBoundaryHonorsRuntimePermit() async {
        // 生产发送边界包含协调器控制的运行时许可：许可关闭（未监听 / 已停止）时
        // 即使权限与安全状态都满足，控制器也不得发出 Cmd+C。
        let permit = RuntimeActionPermit()
        permit.close()
        let eligibility = ActionEligibilityChecker(
            permissions: FakePermissions(accessibility: true, inputMonitoring: true),
            secureInput: FakeSecureInput(active: false),
            sessionSecurity: FakeSessionSecurity(isUnsafeSession: false),
            permit: permit
        )
        let clipboard = FakeClipboard(changeCount: 4, payloadKind: .empty, text: nil)
        let poster = FakeKeyboardPoster()
        let controller = SelectionCopyController(
            clipboard: clipboard,
            poster: poster,
            extractor: .init(),
            eligibility: eligibility
        )

        let result = await controller.copySelection(strategy: .keyContent)

        XCTAssertEqual(result, .unavailable)
        XCTAssertEqual(poster.copyCount, 0)
    }

    func testCopyBoundaryAllowsUnknownFocusWhenGlobalSecureInputIsOff() async {
        let permit = RuntimeActionPermit()
        permit.open(for: 1)
        let eligibility = ActionEligibilityChecker(
            permissions: FakePermissions(accessibility: true, inputMonitoring: true),
            secureInput: FakeSecureInput(active: false, focusState: .unknown),
            sessionSecurity: FakeSessionSecurity(isUnsafeSession: false),
            permit: permit
        )
        let clipboard = FakeClipboard(changeCount: 4, payloadKind: .empty, text: nil)
        let poster = FakeKeyboardPoster { clipboard.changeCount = 5 }
        let controller = SelectionCopyController(
            clipboard: clipboard,
            poster: poster,
            extractor: .init(),
            eligibility: eligibility
        )

        let result = await controller.copySelection(strategy: .keyContent)

        XCTAssertEqual(result, .copied)
        XCTAssertEqual(poster.copyCount, 1)
    }

    func testCopyRechecksEligibilityImmediatelyBeforePosting() async {
        let eligibility = FakeEligibility(isEligible: true)
        let clipboard = FakeClipboard(changeCount: 4, payloadKind: .empty, text: nil)
        let poster = FakeKeyboardPoster()
        let controller = SelectionCopyController(
            clipboard: clipboard,
            poster: poster,
            extractor: .init(),
            eligibility: eligibility
        )

        // 模拟协调器判定之后、实际发送 Cmd+C 之前资格失效（权限撤销/进入安全输入/锁屏）。
        eligibility.isEligible = false
        let result = await controller.copySelection(strategy: .keyContent)

        XCTAssertEqual(result, .unavailable)
        XCTAssertEqual(poster.copyCount, 0)
    }

    func testGenerationBoundCopyRejectsOldGenerationWithoutPosting() async {
        let permit = RuntimeActionPermit()
        permit.open(for: 1)
        let eligibility = ActionEligibilityChecker(
            permissions: FakePermissions(accessibility: true, inputMonitoring: true),
            secureInput: FakeSecureInput(active: false),
            sessionSecurity: FakeSessionSecurity(isUnsafeSession: false),
            permit: permit
        )
        let poster = FakeKeyboardPoster()
        let controller = SelectionCopyController(
            clipboard: FakeClipboard(changeCount: 1, payloadKind: .empty, text: nil),
            poster: poster,
            extractor: .init(),
            eligibility: eligibility
        )

        permit.open(for: 2)
        let result = await controller.copySelection(strategy: .keyContent, expectedGeneration: 1)

        XCTAssertEqual(result, .unavailable)
        XCTAssertEqual(poster.copyCount, 0)
    }

    func testGenerationBoundCopyPostsForCurrentGeneration() async {
        let permit = RuntimeActionPermit()
        permit.open(for: 7)
        let eligibility = ActionEligibilityChecker(
            permissions: FakePermissions(accessibility: true, inputMonitoring: true),
            secureInput: FakeSecureInput(active: false),
            sessionSecurity: FakeSessionSecurity(isUnsafeSession: false),
            permit: permit
        )
        let clipboard = FakeClipboard(changeCount: 1, payloadKind: .empty, text: nil)
        let poster = FakeKeyboardPoster { clipboard.changeCount = 2 }
        let controller = SelectionCopyController(
            clipboard: clipboard,
            poster: poster,
            extractor: .init(),
            eligibility: eligibility
        )

        let result = await controller.copySelection(strategy: .keyContent, expectedGeneration: 7)

        XCTAssertEqual(result, .copied)
        XCTAssertEqual(poster.copyCount, 1)
    }

    func testGenerationBoundCopyKeepsStopAfterAnInProgressPost() async {
        let permit = RuntimeActionPermit()
        permit.open(for: 1)
        let eligibility = ActionEligibilityChecker(
            permissions: FakePermissions(accessibility: true, inputMonitoring: true),
            secureInput: FakeSecureInput(active: false),
            sessionSecurity: FakeSessionSecurity(isUnsafeSession: false),
            permit: permit
        )
        let clipboard = FakeClipboard(changeCount: 1, payloadKind: .empty, text: nil)
        let poster = BlockingCopyPoster { clipboard.changeCount = 2 }
        let controller = SelectionCopyController(
            clipboard: clipboard,
            poster: poster,
            extractor: .init(),
            eligibility: eligibility
        )
        let lifecycleFinished = LockedFlag()
        let operation = SendableCopyOperation(controller: controller)

        let copyTask = Task {
            await operation.run(expectedGeneration: 1)
        }
        await poster.waitUntilStarted()

        let lifecycleTask = Task {
            permit.close()
            permit.open(for: 2)
            lifecycleFinished.set()
        }
        for _ in 0..<20 {
            await Task.yield()
        }
        XCTAssertFalse(lifecycleFinished.isSet)

        poster.releasePost()
        let copyResult = await copyTask.value
        switch copyResult {
        case .copied, .unavailable:
            break
        case .notCopied:
            XCTFail("An in-progress post must either finish before lifecycle close or be invalidated by it")
        }
        await lifecycleTask.value
        XCTAssertTrue(lifecycleFinished.isSet)

        let oldGenerationResult = await controller.copySelection(
            strategy: .keyContent,
            expectedGeneration: 1
        )
        XCTAssertEqual(oldGenerationResult, .unavailable)
        XCTAssertEqual(poster.copyCount, 1)
    }
}

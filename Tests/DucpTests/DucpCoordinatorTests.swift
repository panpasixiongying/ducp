import XCTest
@testable import Ducp

/// Task 7 协调器测试：启停、安全输入放行、复制候选分派与确认粘贴生命周期。
@MainActor
final class DucpCoordinatorTests: XCTestCase {

    // MARK: - 启停

    func testEnableStartsMonitorOnlyWhenBothPermissionsAreGranted() throws {
        let monitor = FakeInputMonitor()
        let coordinator = DucpCoordinator(
            permissions: FakePermissions(accessibility: true, inputMonitoring: true),
            monitor: monitor,
            copyController: FakeCopyController(result: .copied),
            pasteController: FakePasteController(),
            sessionSecurity: FakeSessionSecurity(isUnsafeSession: false)
        )

        try coordinator.setEnabled(true)

        XCTAssertEqual(monitor.startCount, 1)
        XCTAssertEqual(coordinator.status, .enabled)
    }

    func testMissingPermissionKeepsMonitorStopped() throws {
        let monitor = FakeInputMonitor()
        let coordinator = DucpCoordinator(
            permissions: FakePermissions(accessibility: false, inputMonitoring: true),
            monitor: monitor,
            copyController: FakeCopyController(result: .copied),
            pasteController: FakePasteController(),
            sessionSecurity: FakeSessionSecurity(isUnsafeSession: false)
        )

        XCTAssertThrowsError(try coordinator.setEnabled(true))
        XCTAssertEqual(monitor.startCount, 0)
        XCTAssertEqual(coordinator.status, .disabled)
    }

    func testDisableStopsMonitor() throws {
        let context = makeContext()
        try context.coordinator.setEnabled(true)

        try context.coordinator.setEnabled(false)

        XCTAssertEqual(context.monitor.stopCount, 1)
        XCTAssertEqual(context.coordinator.status, .disabled)
    }

    func testDisablingThenReenablingStartsMonitorAgain() throws {
        // makeContext 已启用一次监听。
        let context = makeContext()
        try context.coordinator.setEnabled(false)

        try context.coordinator.setEnabled(true)

        XCTAssertEqual(context.monitor.startCount, 2)
        XCTAssertEqual(context.coordinator.status, .enabled)
    }

    // MARK: - 安全输入放行

    func testSecureInputPassesThroughWithoutCopy() async {
        let context = makeContext(secureInput: FakeSecureInput(active: true))

        let result = dispatchDragEnd(on: context.monitor)

        XCTAssertEqual(result, .pass)
        XCTAssertTrue(context.copy.strategies.isEmpty)
        XCTAssertEqual(context.coordinator.status, .enabled)
    }

    func testSecureTextFocusPassesThroughWithoutCopy() async {
        let context = makeContext(secureInput: FakeSecureInput(active: false, focusState: .secure))

        let result = dispatchDragEnd(on: context.monitor)

        XCTAssertEqual(result, .pass)
        XCTAssertTrue(context.copy.strategies.isEmpty)
    }

    func testTapSelectionChangeDispatchesToCopyController() async throws {
        let monitor = FakeInputMonitor()
        let copy = FakeCopyController(result: .copied)
        let provider = FakeTextSelectionSnapshotProvider([
            TextSelectionSnapshot(selectedText: "", selectedRange: nil, processIdentifier: 42),
            TextSelectionSnapshot(
                selectedText: "key=value",
                selectedRange: NSRange(location: 0, length: 9),
                processIdentifier: 42
            )
        ])
        let store = SettingsStore(defaults: UserDefaults(suiteName: UUID().uuidString)!)
        store.settings = DucpSettings(
            isEnabled: true,
            pasteTrigger: .nextDoubleClick,
            pasteAction: .immediate,
            textStrategy: .keyContent
        )
        let coordinator = DucpCoordinator(
            permissions: FakePermissions(accessibility: true, inputMonitoring: true),
            monitor: monitor,
            copyController: copy,
            pasteController: FakePasteController(),
            settingsStore: store,
            secureInput: FakeSecureInput(active: false),
            sessionSecurity: FakeSessionSecurity(isUnsafeSession: false),
            platform: FakeCoordinatorPlatform(doubleClickInterval: 0.5),
            copyDelay: .zero,
            selectionSnapshotProvider: provider
        )
        try coordinator.setEnabled(true)

        _ = monitor.dispatch(.primaryMouseDown(at: 1, location: .zero))
        XCTAssertEqual(monitor.dispatch(.primaryMouseUp(at: 1.1, location: .zero)), .pass)

        await waitUntil { !copy.strategies.isEmpty }
        XCTAssertEqual(copy.strategies, [.keyContent])
    }

    func testTapWithoutSelectionChangeDoesNotDispatchCopy() async throws {
        let monitor = FakeInputMonitor()
        let copy = FakeCopyController(result: .copied)
        let snapshot = TextSelectionSnapshot(
            selectedText: "already selected",
            selectedRange: NSRange(location: 0, length: 16),
            processIdentifier: 42
        )
        let provider = FakeTextSelectionSnapshotProvider([snapshot, snapshot])
        let store = SettingsStore(defaults: UserDefaults(suiteName: UUID().uuidString)!)
        store.settings = DucpSettings(
            isEnabled: true,
            pasteTrigger: .nextDoubleClick,
            pasteAction: .immediate,
            textStrategy: .keyContent
        )
        let coordinator = DucpCoordinator(
            permissions: FakePermissions(accessibility: true, inputMonitoring: true),
            monitor: monitor,
            copyController: copy,
            pasteController: FakePasteController(),
            settingsStore: store,
            secureInput: FakeSecureInput(active: false),
            sessionSecurity: FakeSessionSecurity(isUnsafeSession: false),
            platform: FakeCoordinatorPlatform(doubleClickInterval: 0.5),
            copyDelay: .zero,
            selectionSnapshotProvider: provider
        )
        try coordinator.setEnabled(true)

        _ = monitor.dispatch(.primaryMouseDown(at: 1, location: .zero))
        _ = monitor.dispatch(.primaryMouseUp(at: 1.1, location: .zero))
        for _ in 0..<20 { await Task.yield() }

        XCTAssertTrue(copy.strategies.isEmpty)
    }

    func testFastSystemDoubleClickInvalidatesEarlierTapSelectionCheck() async throws {
        let monitor = FakeInputMonitor()
        let copy = GatedCopyController()
        let empty = TextSelectionSnapshot(selectedText: "", selectedRange: nil, processIdentifier: 42)
        let selected = TextSelectionSnapshot(
            selectedText: "key=value",
            selectedRange: NSRange(location: 0, length: 9),
            processIdentifier: 42
        )
        let provider = FakeTextSelectionSnapshotProvider([empty, empty, selected])
        let coordinator = DucpCoordinator(
            permissions: FakePermissions(accessibility: true, inputMonitoring: true),
            monitor: monitor,
            copyController: copy,
            pasteController: FakePasteController(),
            secureInput: FakeSecureInput(active: false),
            sessionSecurity: FakeSessionSecurity(isUnsafeSession: false),
            platform: FakeCoordinatorPlatform(doubleClickInterval: 0.5),
            copyDelay: .zero,
            multiClickCopyDelay: .zero,
            selectionSnapshotProvider: provider
        )
        try coordinator.setEnabled(true)

        _ = monitor.dispatch(.primaryMouseDown(at: 1, clickCount: 1))
        _ = monitor.dispatch(.primaryMouseUp(at: 1.01, clickCount: 1))
        _ = monitor.dispatch(.primaryMouseDown(at: 1.1, clickCount: 2))
        _ = monitor.dispatch(.primaryMouseUp(at: 1.11, clickCount: 2))

        await waitUntilSettled(coordinator)
        let startedCount = copy.startedCount
        copy.releasePending()
        await waitUntilSettled(coordinator)

        XCTAssertEqual(startedCount, 1)
    }

    func testFastSystemTripleClickQueuesOnlyFinalCopyCandidate() async throws {
        let monitor = FakeInputMonitor()
        let copy = GatedCopyController()
        let coordinator = DucpCoordinator(
            permissions: FakePermissions(accessibility: true, inputMonitoring: true),
            monitor: monitor,
            copyController: copy,
            pasteController: FakePasteController(),
            secureInput: FakeSecureInput(active: false),
            sessionSecurity: FakeSessionSecurity(isUnsafeSession: false),
            platform: FakeCoordinatorPlatform(doubleClickInterval: 0.5),
            copyDelay: .zero,
            multiClickCopyDelay: .zero,
            selectionSnapshotProvider: FakeTextSelectionSnapshotProvider([nil, nil, nil])
        )
        try coordinator.setEnabled(true)

        for clickCount in 1...3 {
            let timestamp = 1 + TimeInterval(clickCount - 1) * 0.1
            _ = monitor.dispatch(.primaryMouseDown(at: timestamp, clickCount: clickCount))
            _ = monitor.dispatch(.primaryMouseUp(at: timestamp + 0.01, clickCount: clickCount))
        }

        await waitUntilSettled(coordinator)
        let startedCount = copy.startedCount
        copy.releasePending()
        await waitUntilSettled(coordinator)

        XCTAssertEqual(startedCount, 1)
    }

    func testUnknownSecureTextFocusStillDispatchesCopyCandidate() async {
        let context = makeContext(secureInput: FakeSecureInput(active: false, focusState: .unknown))

        let result = dispatchDragEnd(on: context.monitor)

        XCTAssertEqual(result, .pass)
        await waitUntil { !context.copy.strategies.isEmpty }
        XCTAssertEqual(context.copy.strategies, [.keyContent])
        XCTAssertEqual(context.monitor.stopCount, 0)
        XCTAssertEqual(context.coordinator.status, .enabled)
        XCTAssertTrue(context.store.settings.isEnabled)
    }

    // MARK: - 复制候选

    func testCopyCandidateDispatchesToCopyControllerAndArmsPaste() async throws {
        let context = makeContext()

        let result = dispatchDragEnd(on: context.monitor)

        XCTAssertEqual(result, .pass)
        await waitUntilArmed(context)

        XCTAssertEqual(context.copy.strategies, [.keyContent])
        XCTAssertNotEqual(context.coordinator.interactionState, .idle)

        // 复制成功记录后，下一次双击触发粘贴。
        let clicks = dispatchDoubleClick(on: context.monitor, firstAt: 20, secondAt: 20.2)
        XCTAssertEqual(clicks.secondDown, .suppress)
        XCTAssertEqual(context.paste.pasteCount, 1)
    }

    func testCopyCandidateWaitsForInjectedOrderingDelay() async {
        let context = makeContext(copyDelay: .milliseconds(40))
        let startedAt = Date()

        _ = dispatchDragEnd(on: context.monitor)
        for _ in 0..<100 where context.copy.strategies.isEmpty {
            try? await Task.sleep(for: .milliseconds(1))
        }

        XCTAssertFalse(context.copy.strategies.isEmpty)
        XCTAssertGreaterThanOrEqual(Date().timeIntervalSince(startedAt), 0.02)
    }

    func testCopyCandidatePassesThroughWhenCopyUnavailable() async {
        let context = makeContext(copyResult: .notCopied)

        let result = dispatchDragEnd(on: context.monitor)

        XCTAssertEqual(result, .pass)
        await waitUntilSettled(context)

        // 复制未成功：不武装下一次双击粘贴。
        let clicks = dispatchDoubleClick(on: context.monitor, firstAt: 20, secondAt: 20.2)
        XCTAssertEqual(clicks.secondDown, .pass)
        XCTAssertEqual(context.paste.pasteCount, 0)
    }

    // MARK: - 立即粘贴

    func testDoubleClickPastesImmediatelyInImmediateMode() throws {
        let context = makeContext(pasteAction: .immediate)
        armCopy(context)

        let clicks = dispatchDoubleClick(on: context.monitor, firstAt: 50, secondAt: 50.2)

        XCTAssertEqual(clicks.firstDown, .pass)
        XCTAssertEqual(clicks.firstUp, .pass)
        XCTAssertEqual(clicks.secondDown, .suppress)
        XCTAssertEqual(clicks.secondUp, .suppress)
        XCTAssertEqual(context.paste.pasteCount, 1)
        XCTAssertEqual(context.coordinator.status, .enabled)
    }

    func testOrdinaryDoubleClickDoesNotPasteWhenNotArmed() throws {
        let context = makeContext(pasteAction: .immediate)

        let clicks = dispatchDoubleClick(on: context.monitor, firstAt: 50, secondAt: 50.2)

        XCTAssertEqual(clicks.secondDown, .pass)
        XCTAssertEqual(context.paste.pasteCount, 0)
    }

    // MARK: - 确认粘贴生命周期

    func testConfirmModeShowsConfirmationAndPastesOnlyOnConfirm() throws {
        let context = makeContext(pasteAction: .confirm)
        armCopy(context)

        let clicks = dispatchDoubleClick(on: context.monitor, firstAt: 50, secondAt: 50.2)

        XCTAssertEqual(clicks.secondDown, .suppress)
        XCTAssertEqual(context.paste.pasteCount, 0)
        XCTAssertEqual(context.coordinator.status, .pendingConfirmation)

        context.coordinator.confirmPendingPaste()

        XCTAssertEqual(context.paste.pasteCount, 1)
        XCTAssertEqual(context.coordinator.status, .enabled)
    }

    func testCancelPendingPastePostsNothing() throws {
        let context = makeContext(pasteAction: .confirm)
        armCopy(context)
        _ = dispatchDoubleClick(on: context.monitor, firstAt: 50, secondAt: 50.2)

        context.coordinator.cancelPendingPaste()

        XCTAssertEqual(context.paste.pasteCount, 0)
        XCTAssertEqual(context.coordinator.status, .enabled)
    }

    func testCancelThenConfirmDoesNotPaste() throws {
        let context = makeContext(pasteAction: .confirm)
        armCopy(context)
        _ = dispatchDoubleClick(on: context.monitor, firstAt: 50, secondAt: 50.2)

        context.coordinator.cancelPendingPaste()
        context.coordinator.confirmPendingPaste()

        XCTAssertEqual(context.paste.pasteCount, 0)
        XCTAssertEqual(context.coordinator.status, .enabled)
    }

    func testDuplicateConfirmationPastesOnlyOnce() throws {
        let context = makeContext(pasteAction: .confirm)
        armCopy(context)
        _ = dispatchDoubleClick(on: context.monitor, firstAt: 50, secondAt: 50.2)

        context.coordinator.confirmPendingPaste()
        context.coordinator.confirmPendingPaste()

        XCTAssertEqual(context.paste.pasteCount, 1)
        XCTAssertEqual(context.coordinator.status, .enabled)
    }

    func testConfirmingWithoutPendingConfirmationDoesNotPaste() throws {
        let context = makeContext(pasteAction: .confirm)

        context.coordinator.confirmPendingPaste()

        XCTAssertEqual(context.paste.pasteCount, 0)
    }

    // MARK: - Fix Round 1: 会话安全（登录/锁屏）

    func testEnableFailsClosedWhenSessionIsUnsafe() throws {
        let monitor = FakeInputMonitor()
        let store = SettingsStore(defaults: UserDefaults(suiteName: UUID().uuidString)!)
        store.settings = DucpSettings(
            isEnabled: true,
            pasteTrigger: .nextDoubleClick,
            pasteAction: .immediate,
            textStrategy: .keyContent
        )
        let coordinator = DucpCoordinator(
            permissions: FakePermissions(accessibility: true, inputMonitoring: true),
            monitor: monitor,
            copyController: FakeCopyController(result: .copied),
            pasteController: FakePasteController(),
            settingsStore: store,
            sessionSecurity: FakeSessionSecurity(isUnsafeSession: true),
            platform: FakeCoordinatorPlatform(doubleClickInterval: 0.5)
        )

        XCTAssertThrowsError(try coordinator.setEnabled(true)) { error in
            XCTAssertEqual(error as? DucpPermissionError, .unsafeSession)
        }
        XCTAssertEqual(monitor.startCount, 0)
        XCTAssertEqual(coordinator.status, .disabled)
        XCTAssertFalse(store.settings.isEnabled)
    }

    func testRuntimeUnsafeSessionStopsMonitorAndPasses() throws {
        let context = makeContext()
        XCTAssertEqual(context.monitor.startCount, 1)

        context.sessionSecurity.isUnsafeSession = true
        let result = dispatchDragEnd(on: context.monitor)

        XCTAssertEqual(result, .pass)
        XCTAssertEqual(context.monitor.stopCount, 1)
        XCTAssertEqual(context.coordinator.status, .disabled)
        XCTAssertFalse(context.store.settings.isEnabled)
        XCTAssertTrue(context.copy.strategies.isEmpty)
    }

    func testTapDisabledStopsMonitorAndPersistsDisabled() async {
        let context = makeContext()
        XCTAssertTrue(context.store.settings.isEnabled)

        context.monitor.onTapDisabled?()
        await waitUntilSettled(context)

        XCTAssertEqual(context.monitor.stopCount, 1)
        XCTAssertEqual(context.coordinator.status, .disabled)
        XCTAssertFalse(context.store.settings.isEnabled)
    }

    // MARK: - Fix Round 1: 持久化状态与运行时一致

    func testDisablePersistsIsEnabledFalse() throws {
        let context = makeContext()
        XCTAssertTrue(context.store.settings.isEnabled)

        try context.coordinator.setEnabled(false)

        XCTAssertFalse(context.store.settings.isEnabled)
        XCTAssertEqual(context.coordinator.status, .disabled)
    }

    func testEnableFailurePersistsDisabled() throws {
        let context = makeContext(accessibility: false)

        XCTAssertEqual(context.monitor.startCount, 0)
        XCTAssertEqual(context.coordinator.status, .disabled)
        XCTAssertFalse(context.store.settings.isEnabled)
    }

    // MARK: - Fix Round 1: 每次生成事件前的资格复核

    func testImmediatePasteDoesNotPostWhenIneligible() throws {
        let context = makeContext(pasteAction: .immediate, eligibility: FakeEligibility(isEligible: false))
        armCopy(context)

        _ = dispatchDoubleClick(on: context.monitor, firstAt: 50, secondAt: 50.2)

        XCTAssertEqual(context.paste.pasteCount, 0)
        XCTAssertEqual(context.monitor.stopCount, 1)
        XCTAssertEqual(context.coordinator.status, .disabled)
        XCTAssertFalse(context.store.settings.isEnabled)
    }

    func testConfirmBlockedByIneligibleStateDoesNotPost() throws {
        let eligibility = FakeEligibility(isEligible: true)
        let context = makeContext(pasteAction: .confirm, eligibility: eligibility)
        armCopy(context)
        _ = dispatchDoubleClick(on: context.monitor, firstAt: 50, secondAt: 50.2)
        XCTAssertEqual(context.coordinator.status, .pendingConfirmation)

        eligibility.isEligible = false
        context.coordinator.confirmPendingPaste()

        XCTAssertEqual(context.paste.pasteCount, 0)
        XCTAssertEqual(context.monitor.stopCount, 1)
        XCTAssertEqual(context.coordinator.status, .disabled)
        XCTAssertFalse(context.store.settings.isEnabled)
    }

    func testConfirmBlockedByUnsafeSessionStopsMonitor() throws {
        let context = makeContext(pasteAction: .confirm)
        armCopy(context)
        _ = dispatchDoubleClick(on: context.monitor, firstAt: 50, secondAt: 50.2)
        XCTAssertEqual(context.coordinator.status, .pendingConfirmation)

        context.sessionSecurity.isUnsafeSession = true
        context.coordinator.confirmPendingPaste()

        XCTAssertEqual(context.paste.pasteCount, 0)
        XCTAssertEqual(context.monitor.stopCount, 1)
        XCTAssertEqual(context.coordinator.status, .disabled)
        XCTAssertFalse(context.store.settings.isEnabled)
    }

    func testCopyCandidateDoesNotDispatchWhenIneligible() async throws {
        let context = makeContext(eligibility: FakeEligibility(isEligible: false))

        let result = dispatchDragEnd(on: context.monitor)

        XCTAssertEqual(result, .pass)
        await waitUntilSettled(context)
        XCTAssertTrue(context.copy.strategies.isEmpty)
        XCTAssertEqual(context.coordinator.interactionState, .idle)
        XCTAssertEqual(context.monitor.stopCount, 1)
        XCTAssertEqual(context.coordinator.status, .disabled)
        XCTAssertFalse(context.store.settings.isEnabled)
    }

    func testConfirmationRequestBlockedByIneligibleStateFailCloses() throws {
        let context = makeContext(pasteAction: .confirm, eligibility: FakeEligibility(isEligible: false))
        armCopy(context)

        let clicks = dispatchDoubleClick(on: context.monitor, firstAt: 50, secondAt: 50.2)

        XCTAssertEqual(clicks.secondDown, .suppress)
        XCTAssertEqual(context.paste.pasteCount, 0)
        XCTAssertEqual(context.monitor.stopCount, 1)
        XCTAssertEqual(context.coordinator.status, .disabled)
        XCTAssertFalse(context.store.settings.isEnabled)
    }

    func testCancelPendingPasteBlockedByIneligibleStateFailCloses() throws {
        let eligibility = FakeEligibility()
        let context = makeContext(pasteAction: .confirm, eligibility: eligibility)
        armCopy(context)
        _ = dispatchDoubleClick(on: context.monitor, firstAt: 50, secondAt: 50.2)
        eligibility.isEligible = false

        context.coordinator.cancelPendingPaste()

        XCTAssertEqual(context.paste.pasteCount, 0)
        XCTAssertEqual(context.monitor.stopCount, 1)
        XCTAssertEqual(context.coordinator.status, .disabled)
        XCTAssertFalse(context.store.settings.isEnabled)
    }

    func testConfirmationResolutionClearsInterveningClickHistory() throws {
        let context = makeContext(pasteAction: .confirm, pasteTrigger: .shiftDoubleClick)
        _ = dispatchDoubleClick(
            on: context.monitor,
            firstAt: 1,
            secondAt: 1.2,
            modifiers: [.shift]
        )
        XCTAssertEqual(context.coordinator.status, .pendingConfirmation)

        _ = context.monitor.dispatch(.primaryMouseDown(at: 2))
        _ = context.monitor.dispatch(.primaryMouseUp(at: 2.01))
        context.coordinator.confirmPendingPaste()

        let firstClickAfterResolution = context.monitor.dispatch(
            .primaryMouseDown(at: 2.2, modifiers: [.shift])
        )

        XCTAssertEqual(firstClickAfterResolution, .pass)
        XCTAssertEqual(context.paste.pasteCount, 1)
    }

    func testCopyBoundaryRechecksEligibilityAfterDispatch() async throws {
        // 顺序资格检查器：协调器判定时（调用 1）返回 true，复制控制器发送边界复核
        // （调用 2）返回 false，确定性模拟“判定合格、执行前已不合格”的过渡。
        let eligibility = SequencedEligibility([true, true, false])
        let clipboard = FakeClipboard(changeCount: 1, payloadKind: .empty, text: nil)
        let poster = FakeKeyboardPoster()
        let copyController = SelectionCopyController(
            clipboard: clipboard,
            poster: poster,
            extractor: KeyContentExtractor(),
            eligibility: eligibility
        )
        let monitor = FakeInputMonitor()
        let paste = FakePasteController()
        let store = SettingsStore(defaults: UserDefaults(suiteName: UUID().uuidString)!)
        store.settings = DucpSettings(
            isEnabled: true,
            pasteTrigger: .nextDoubleClick,
            pasteAction: .immediate,
            textStrategy: .keyContent
        )
        let coordinator = DucpCoordinator(
            permissions: FakePermissions(accessibility: true, inputMonitoring: true),
            monitor: monitor,
            copyController: copyController,
            pasteController: paste,
            settingsStore: store,
            secureInput: FakeSecureInput(active: false),
            sessionSecurity: FakeSessionSecurity(isUnsafeSession: false),
            platform: FakeCoordinatorPlatform(doubleClickInterval: 0.5),
            eligibility: eligibility,
            copyDelay: .zero
        )
        try coordinator.setEnabled(true)

        // 触发复制候选：协调器判定时资格成立，把候选交给复制控制器；
        // 复制控制器边界复核失败 → .unavailable → 协调器 fail-closed。
        _ = monitor.dispatch(.primaryMouseDown(at: 10, location: .zero))
        _ = monitor.dispatch(.primaryMouseDragged(at: 10.01, location: CGPoint(x: 50, y: 0)))
        let dragEnd = monitor.dispatch(.primaryMouseUp(at: 10.02, location: CGPoint(x: 50, y: 0)))
        XCTAssertEqual(dragEnd, .pass)

        await waitUntil { coordinator.status == .disabled }

        XCTAssertEqual(poster.copyCount, 0)
        XCTAssertEqual(coordinator.interactionState, .idle)
        XCTAssertEqual(monitor.stopCount, 1)
        XCTAssertEqual(coordinator.status, .disabled)
        XCTAssertFalse(store.settings.isEnabled)
    }

    func testNonMainThreadHandlerPassesThrough() throws {
        let monitor = FakeInputMonitor()
        let coordinator = DucpCoordinator(
            permissions: FakePermissions(accessibility: true, inputMonitoring: true),
            monitor: monitor,
            copyController: FakeCopyController(result: .copied),
            pasteController: FakePasteController(),
            sessionSecurity: FakeSessionSecurity(isUnsafeSession: false),
            platform: FakeCoordinatorPlatform(doubleClickInterval: 0.5, isMainThread: false)
        )
        try coordinator.setEnabled(true)

        let result = monitor.dispatch(.primaryMouseDown(at: 1, location: .zero))

        XCTAssertEqual(result, .pass)
    }

    // MARK: - Fix Round 2: 控制器拒绝时 fail-close

    func testImmediatePasteBoundaryUnavailableFailCloses() throws {
        let eligibility = SequencedEligibility([true, false])
        let poster = FakeKeyboardPoster()
        let paste = PasteController(poster: poster, eligibility: eligibility)
        let monitor = FakeInputMonitor()
        let store = SettingsStore(defaults: UserDefaults(suiteName: UUID().uuidString)!)
        store.settings = DucpSettings(
            isEnabled: true,
            pasteTrigger: .nextDoubleClick,
            pasteAction: .immediate,
            textStrategy: .keyContent
        )
        let coordinator = DucpCoordinator(
            permissions: FakePermissions(accessibility: true, inputMonitoring: true),
            monitor: monitor,
            copyController: FakeCopyController(result: .copied),
            pasteController: paste,
            settingsStore: store,
            secureInput: FakeSecureInput(active: false),
            sessionSecurity: FakeSessionSecurity(isUnsafeSession: false),
            platform: FakeCoordinatorPlatform(doubleClickInterval: 0.5),
            eligibility: eligibility
        )
        try coordinator.setEnabled(true)
        armCopy(coordinator, at: 50)

        // 协调器判定时合格（调用 1 → true），PasteController 发送边界复核不合格
        // （调用 2 → false）→ .unavailable → 协调器 fail-closed。
        _ = dispatchDoubleClick(on: monitor, firstAt: 50, secondAt: 50.2)

        XCTAssertEqual(poster.pasteCount, 0)
        XCTAssertEqual(monitor.stopCount, 1)
        XCTAssertEqual(coordinator.status, .disabled)
        XCTAssertFalse(store.settings.isEnabled)
        XCTAssertEqual(coordinator.interactionState, .idle)
    }

    func testConfirmPasteBoundaryUnavailableFailCloses() throws {
        let eligibility = SequencedEligibility([true, true, false])
        let poster = FakeKeyboardPoster()
        let paste = PasteController(poster: poster, eligibility: eligibility)
        let monitor = FakeInputMonitor()
        let store = SettingsStore(defaults: UserDefaults(suiteName: UUID().uuidString)!)
        store.settings = DucpSettings(
            isEnabled: true,
            pasteTrigger: .nextDoubleClick,
            pasteAction: .confirm,
            textStrategy: .keyContent
        )
        let coordinator = DucpCoordinator(
            permissions: FakePermissions(accessibility: true, inputMonitoring: true),
            monitor: monitor,
            copyController: FakeCopyController(result: .copied),
            pasteController: paste,
            settingsStore: store,
            secureInput: FakeSecureInput(active: false),
            sessionSecurity: FakeSessionSecurity(isUnsafeSession: false),
            platform: FakeCoordinatorPlatform(doubleClickInterval: 0.5),
            eligibility: eligibility
        )
        try coordinator.setEnabled(true)
        armCopy(coordinator, at: 50)
        _ = dispatchDoubleClick(on: monitor, firstAt: 50, secondAt: 50.2)
        XCTAssertEqual(coordinator.status, .pendingConfirmation)

        // 协调器级复核（调用 2 → true）通过，但 PasteController 发送边界复核
        // （调用 3 → false）返回 .unavailable → 无键盘事件并 fail-closed。
        coordinator.confirmPendingPaste()

        XCTAssertEqual(poster.pasteCount, 0)
        XCTAssertEqual(monitor.stopCount, 1)
        XCTAssertEqual(coordinator.status, .disabled)
        XCTAssertFalse(store.settings.isEnabled)
        XCTAssertEqual(coordinator.interactionState, .idle)
    }

    // MARK: - Fix Round 2: 监听世代（陈旧 tap 禁用回调 no-op）

    func testStaleTapDisabledCallbackDoesNotStopReenabledMonitor() async throws {
        let context = makeContext()
        XCTAssertEqual(context.monitor.startCount, 1)

        // 排队一个 tap 禁用回调（异步 bounce 尚未执行，捕获的是旧世代）。
        context.monitor.onTapDisabled?()
        // 禁用并重新启用：新世代，新监听在运行。
        try context.coordinator.setEnabled(false)
        try context.coordinator.setEnabled(true)
        XCTAssertEqual(context.monitor.startCount, 2)

        // 排队的陈旧回调执行：应 no-op，不停掉新监听。
        await waitUntilSettled(context)

        XCTAssertEqual(context.monitor.stopCount, 1)  // 只有 setEnabled(false) 那一次
        XCTAssertEqual(context.coordinator.status, .enabled)
        XCTAssertTrue(context.store.settings.isEnabled)

        // 新世代下的真实回调仍然生效：证明回调机制本身可用、陈旧判定确实被忽略。
        context.monitor.onTapDisabled?()
        await waitUntilSettled(context)

        XCTAssertEqual(context.monitor.stopCount, 2)
        XCTAssertEqual(context.coordinator.status, .disabled)
        XCTAssertFalse(context.store.settings.isEnabled)
    }

    // MARK: - Fix Round 2: monitor.start 失败 fail-close

    func testMonitorStartFailureResetsStateAndPersistsDisabled() throws {
        let monitor = ThrowingInputMonitor()
        let store = SettingsStore(defaults: UserDefaults(suiteName: UUID().uuidString)!)
        store.settings = DucpSettings(
            isEnabled: true,
            pasteTrigger: .nextDoubleClick,
            pasteAction: .immediate,
            textStrategy: .keyContent
        )
        let coordinator = DucpCoordinator(
            permissions: FakePermissions(accessibility: true, inputMonitoring: true),
            monitor: monitor,
            copyController: FakeCopyController(result: .copied),
            pasteController: FakePasteController(),
            settingsStore: store,
            secureInput: FakeSecureInput(active: false),
            sessionSecurity: FakeSessionSecurity(isUnsafeSession: false),
            platform: FakeCoordinatorPlatform(doubleClickInterval: 0.5)
        )

        XCTAssertThrowsError(try coordinator.setEnabled(true)) { error in
            XCTAssertEqual(error as? InputMonitorError, .tapCreationFailed)
        }
        XCTAssertEqual(monitor.startCount, 1)
        XCTAssertEqual(monitor.stopCount, 1)
        XCTAssertEqual(coordinator.status, .disabled)
        XCTAssertFalse(store.settings.isEnabled)
        XCTAssertEqual(coordinator.interactionState, .idle)
    }

    // MARK: - Fix Round 3: 运行时许可与复制世代绑定

    func testRuntimePermitClosedOnDisableAndReopenedOnStart() throws {
        let permit = RuntimeActionPermit()
        let monitor = FakeInputMonitor()
        let coordinator = DucpCoordinator(
            permissions: FakePermissions(accessibility: true, inputMonitoring: true),
            monitor: monitor,
            copyController: FakeCopyController(result: .copied),
            pasteController: FakePasteController(),
            sessionSecurity: FakeSessionSecurity(isUnsafeSession: false),
            platform: FakeCoordinatorPlatform(doubleClickInterval: 0.5),
            permit: permit
        )
        XCTAssertFalse(permit.isOpen(for: 1))  // 初始 fail-closed：未启动监听

        try coordinator.setEnabled(true)
        XCTAssertTrue(permit.isOpen(for: 1))  // 仅在监听启动成功后打开

        try coordinator.setEnabled(false)
        XCTAssertFalse(permit.isOpen(for: 1))  // 停止前先关闭
    }

    func testCoordinatorUsesGenerationBoundCopyOperationForCurrentGeneration() async throws {
        let copy = GenerationAwareFakeCopyController()
        let monitor = FakeInputMonitor()
        let coordinator = DucpCoordinator(
            permissions: FakePermissions(accessibility: true, inputMonitoring: true),
            monitor: monitor,
            copyController: copy,
            pasteController: FakePasteController(),
            secureInput: FakeSecureInput(active: false),
            sessionSecurity: FakeSessionSecurity(isUnsafeSession: false),
            platform: FakeCoordinatorPlatform(doubleClickInterval: 0.5),
            copyDelay: .zero
        )
        try coordinator.setEnabled(true)

        _ = dispatchDragEnd(on: monitor)
        await waitUntil { copy.expectedGenerations.count == 1 }

        XCTAssertEqual(copy.expectedGenerations, [1])
        XCTAssertEqual(copy.legacyCallCount, 0)
        XCTAssertEqual(coordinator.status, .enabled)
    }

    func testStaleQueuedCopyDoesNotDispatchAfterDisableReenable() async throws {
        let gated = GatedCopyController()
        let monitor = FakeInputMonitor()
        let store = SettingsStore(defaults: UserDefaults(suiteName: UUID().uuidString)!)
        store.settings = DucpSettings(
            isEnabled: true,
            pasteTrigger: .nextDoubleClick,
            pasteAction: .immediate,
            textStrategy: .keyContent
        )
        let coordinator = DucpCoordinator(
            permissions: FakePermissions(accessibility: true, inputMonitoring: true),
            monitor: monitor,
            copyController: gated,
            pasteController: FakePasteController(),
            settingsStore: store,
            secureInput: FakeSecureInput(active: false),
            sessionSecurity: FakeSessionSecurity(isUnsafeSession: false),
            platform: FakeCoordinatorPlatform(doubleClickInterval: 0.5),
            copyDelay: .zero
        )
        try coordinator.setEnabled(true)
        XCTAssertEqual(monitor.startCount, 1)

        // 触发复制候选：复制任务排队（尚未执行），捕获当前世代 1。
        _ = dispatchDragEnd(on: monitor)

        // 不 yield，同步禁用并重新启用：新世代，排队的陈旧任务仍未执行。
        try coordinator.setEnabled(false)
        try coordinator.setEnabled(true)
        XCTAssertEqual(monitor.startCount, 2)

        // 让排队的陈旧复制任务执行：世代已变，不应交给复制控制器（不发 Cmd+C）。
        await waitUntilSettled(coordinator)

        XCTAssertEqual(gated.startedCount, 0)
        XCTAssertTrue(gated.strategies.isEmpty)
        XCTAssertEqual(coordinator.interactionState, .idle)
        XCTAssertEqual(coordinator.status, .enabled)
        XCTAssertEqual(monitor.stopCount, 1)  // 只有 setEnabled(false) 那一次
        XCTAssertTrue(store.settings.isEnabled)
    }

    func testNewMouseDownDoesNotCancelQueuedDragCopy() async throws {
        let copy = GatedCopyController()
        let monitor = FakeInputMonitor()
        let coordinator = DucpCoordinator(
            permissions: FakePermissions(accessibility: true, inputMonitoring: true),
            monitor: monitor,
            copyController: copy,
            pasteController: FakePasteController(),
            secureInput: FakeSecureInput(active: false),
            sessionSecurity: FakeSessionSecurity(isUnsafeSession: false),
            platform: FakeCoordinatorPlatform(doubleClickInterval: 0.5),
            copyDelay: .zero
        )
        try coordinator.setEnabled(true)

        _ = dispatchDragEnd(on: monitor)
        _ = monitor.dispatch(.primaryMouseDown(at: 20, clickCount: 1))
        await waitUntil { copy.startedCount == 1 }
        let startedCount = copy.startedCount
        copy.releasePending()
        await waitUntilSettled(coordinator)

        XCTAssertEqual(startedCount, 1)
    }

    func testHeldDragCopyResultArmsPasteAfterNewMouseDown() async throws {
        let copy = GatedCopyController()
        let monitor = FakeInputMonitor()
        let coordinator = DucpCoordinator(
            permissions: FakePermissions(accessibility: true, inputMonitoring: true),
            monitor: monitor,
            copyController: copy,
            pasteController: FakePasteController(),
            secureInput: FakeSecureInput(active: false),
            sessionSecurity: FakeSessionSecurity(isUnsafeSession: false),
            platform: FakeCoordinatorPlatform(doubleClickInterval: 0.5),
            copyDelay: .zero
        )
        try coordinator.setEnabled(true)

        _ = dispatchDragEnd(on: monitor)
        await waitUntil { copy.startedCount == 1 }
        _ = monitor.dispatch(.primaryMouseDown(at: 20, clickCount: 1))
        copy.releasePending()
        await waitUntil { coordinator.interactionState != .idle }

        XCTAssertNotEqual(coordinator.interactionState, .idle)
    }

    func testHeldUnavailableDragCopyStillFailsClosedAfterNewMouseDown() async throws {
        let copy = GatedCopyController()
        copy.result = .unavailable
        let monitor = FakeInputMonitor()
        let coordinator = DucpCoordinator(
            permissions: FakePermissions(accessibility: true, inputMonitoring: true),
            monitor: monitor,
            copyController: copy,
            pasteController: FakePasteController(),
            secureInput: FakeSecureInput(active: false),
            sessionSecurity: FakeSessionSecurity(isUnsafeSession: false),
            platform: FakeCoordinatorPlatform(doubleClickInterval: 0.5),
            copyDelay: .zero
        )
        try coordinator.setEnabled(true)

        _ = dispatchDragEnd(on: monitor)
        await waitUntil { copy.startedCount == 1 }
        _ = monitor.dispatch(.primaryMouseDown(at: 20, clickCount: 1))
        copy.releasePending()
        await waitUntil { coordinator.status == .disabled }

        XCTAssertEqual(coordinator.status, .disabled)
        XCTAssertEqual(monitor.stopCount, 1)
    }

    func testStaleHeldCopyResultIgnoredAfterDisableReenable() async throws {
        let gated = GatedCopyController()
        let monitor = FakeInputMonitor()
        let paste = FakePasteController()
        let store = SettingsStore(defaults: UserDefaults(suiteName: UUID().uuidString)!)
        store.settings = DucpSettings(
            isEnabled: true,
            pasteTrigger: .nextDoubleClick,
            pasteAction: .immediate,
            textStrategy: .keyContent
        )
        let coordinator = DucpCoordinator(
            permissions: FakePermissions(accessibility: true, inputMonitoring: true),
            monitor: monitor,
            copyController: gated,
            pasteController: paste,
            settingsStore: store,
            secureInput: FakeSecureInput(active: false),
            sessionSecurity: FakeSessionSecurity(isUnsafeSession: false),
            platform: FakeCoordinatorPlatform(doubleClickInterval: 0.5),
            copyDelay: .zero
        )
        try coordinator.setEnabled(true)

        // 触发复制候选，等待复制任务真正开始（挂起等待释放）。
        _ = dispatchDragEnd(on: monitor)
        await waitUntil { gated.startedCount == 1 }

        // 禁用并重新启用：新世代监听在运行。
        try coordinator.setEnabled(false)
        try coordinator.setEnabled(true)
        XCTAssertEqual(monitor.startCount, 2)

        // 释放旧的挂起复制：结果必须被忽略。
        gated.releasePending()
        await waitUntilSettled(coordinator)

        // 旧结果不武装新监听：下一次双击不粘贴。
        let clicks = dispatchDoubleClick(on: monitor, firstAt: 60, secondAt: 60.2)
        XCTAssertEqual(clicks.secondDown, .pass)
        XCTAssertEqual(paste.pasteCount, 0)
        XCTAssertEqual(coordinator.interactionState, .idle)
        XCTAssertEqual(coordinator.status, .enabled)
        XCTAssertEqual(monitor.stopCount, 1)  // 只有 setEnabled(false) 那一次
        XCTAssertTrue(store.settings.isEnabled)
    }

    // MARK: - 帮助方法

    private struct Context {
        let coordinator: DucpCoordinator
        let monitor: FakeInputMonitor
        let copy: FakeCopyController
        let paste: FakePasteController
        let sessionSecurity: FakeSessionSecurity
        let store: SettingsStore
    }

    private func makeContext(
        accessibility: Bool = true,
        inputMonitoring: Bool = true,
        pasteAction: PasteAction = .immediate,
        pasteTrigger: PasteTrigger = .nextDoubleClick,
        copyResult: CopyResult = .copied,
        secureInput: FakeSecureInput = FakeSecureInput(active: false),
        eligibility: ActionEligibilityChecking? = nil,
        copyDelay: Duration = .zero
    ) -> Context {
        let monitor = FakeInputMonitor()
        let copy = FakeCopyController(result: copyResult)
        let paste = FakePasteController()
        let store = SettingsStore(defaults: UserDefaults(suiteName: UUID().uuidString)!)
        store.settings = DucpSettings(
            isEnabled: true,
            pasteTrigger: pasteTrigger,
            pasteAction: pasteAction,
            textStrategy: .keyContent
        )
        let session = FakeSessionSecurity(isUnsafeSession: false)
        let coordinator = DucpCoordinator(
            permissions: FakePermissions(accessibility: accessibility, inputMonitoring: inputMonitoring),
            monitor: monitor,
            copyController: copy,
            pasteController: paste,
            settingsStore: store,
            secureInput: secureInput,
            sessionSecurity: session,
            platform: FakeCoordinatorPlatform(doubleClickInterval: 0.5),
            eligibility: eligibility,
            copyDelay: copyDelay
        )
        try? coordinator.setEnabled(true)
        return Context(
            coordinator: coordinator,
            monitor: monitor,
            copy: copy,
            paste: paste,
            sessionSecurity: session,
            store: store
        )
    }

    private func armCopy(_ context: Context, at timestamp: TimeInterval = 50) {
        context.coordinator.interactionState.recordSuccessfulCopy(at: Date(timeIntervalSince1970: timestamp))
    }

    private func armCopy(_ coordinator: DucpCoordinator, at timestamp: TimeInterval = 50) {
        coordinator.interactionState.recordSuccessfulCopy(at: Date(timeIntervalSince1970: timestamp))
    }

    /// 等待某条件成立（最多让步 100 次），用于确定性等待异步副作用落定。
    private func waitUntil(_ condition: () -> Bool) async {
        for _ in 0..<100 where !condition() {
            await Task.yield()
        }
    }

    @discardableResult
    private func dispatchDragEnd(on monitor: FakeInputMonitor, at timestamp: TimeInterval = 10) -> InputDisposition {
        _ = monitor.dispatch(.primaryMouseDown(at: timestamp, location: .zero))
        _ = monitor.dispatch(.primaryMouseDragged(at: timestamp + 0.01, location: CGPoint(x: 50, y: 0)))
        return monitor.dispatch(.primaryMouseUp(at: timestamp + 0.02, location: CGPoint(x: 50, y: 0)))
    }

    private func dispatchDoubleClick(
        on monitor: FakeInputMonitor,
        firstAt firstDownTime: TimeInterval,
        secondAt secondDownTime: TimeInterval,
        modifiers: InputModifiers = []
    ) -> (firstDown: InputDisposition, firstUp: InputDisposition, secondDown: InputDisposition, secondUp: InputDisposition) {
        let firstDown = monitor.dispatch(.primaryMouseDown(at: firstDownTime, modifiers: modifiers))
        let firstUp = monitor.dispatch(.primaryMouseUp(at: firstDownTime + 0.01, modifiers: modifiers))
        let secondDown = monitor.dispatch(.primaryMouseDown(at: secondDownTime, modifiers: modifiers))
        let secondUp = monitor.dispatch(.primaryMouseUp(at: secondDownTime + 0.01, modifiers: modifiers))
        return (firstDown, firstUp, secondDown, secondUp)
    }

    /// 等待协调器把复制候选交给复制控制器并完成状态推进。
    private func waitUntilArmed(_ context: Context) async {
        for _ in 0..<100 where context.coordinator.interactionState == .idle {
            await Task.yield()
        }
    }

    /// 等待复制候选的不成功路径（复制未成功时状态保持 idle）落定。
    private func waitUntilSettled(_ context: Context) async {
        for _ in 0..<100 {
            await Task.yield()
        }
    }

    /// 等待给定协调器上的异步副作用（复制候选任务）落定。
    private func waitUntilSettled(_ coordinator: DucpCoordinator) async {
        for _ in 0..<100 {
            await Task.yield()
        }
    }
}

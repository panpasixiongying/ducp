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
            pasteController: FakePasteController()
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
            pasteController: FakePasteController()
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
        let context = makeContext(secureInput: FakeSecureInput(active: false, focusedElementIsSecureText: true))

        let result = dispatchDragEnd(on: context.monitor)

        XCTAssertEqual(result, .pass)
        XCTAssertTrue(context.copy.strategies.isEmpty)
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

    // MARK: - 帮助方法

    private struct Context {
        let coordinator: DucpCoordinator
        let monitor: FakeInputMonitor
        let copy: FakeCopyController
        let paste: FakePasteController
    }

    private func makeContext(
        accessibility: Bool = true,
        inputMonitoring: Bool = true,
        pasteAction: PasteAction = .immediate,
        pasteTrigger: PasteTrigger = .nextDoubleClick,
        copyResult: CopyResult = .copied,
        secureInput: FakeSecureInput = FakeSecureInput(active: false)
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
        let coordinator = DucpCoordinator(
            permissions: FakePermissions(accessibility: accessibility, inputMonitoring: inputMonitoring),
            monitor: monitor,
            copyController: copy,
            pasteController: paste,
            settingsStore: store,
            secureInput: secureInput,
            doubleClickInterval: { 0.5 }
        )
        try? coordinator.setEnabled(true)
        return Context(coordinator: coordinator, monitor: monitor, copy: copy, paste: paste)
    }

    private func armCopy(_ context: Context, at timestamp: TimeInterval = 50) {
        context.coordinator.interactionState.recordSuccessfulCopy(at: Date(timeIntervalSince1970: timestamp))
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
}

import XCTest
import CoreGraphics
@testable import Ducp

/// Task 6 手势判定与输入监听测试：
/// 覆盖下一次双击拦截、Shift 双击、60 秒过期、合成事件标签过滤、
/// 拖动结束复制候选、确认期间暂停复制候选、安全输入放行和监听被禁用时只重启一次。
final class GestureClassifierTests: XCTestCase {
    private func settings(_ trigger: PasteTrigger) -> DucpSettings {
        DucpSettings(
            isEnabled: true,
            pasteTrigger: trigger,
            pasteAction: .immediate,
            textStrategy: .keyContent
        )
    }

    // MARK: - 双击判定

    func testNextDoubleClickSwallowsOnlySecondClickWhenCopyIsArmed() {
        var classifier = GestureClassifier(doubleClickInterval: 0.5)
        var state = InteractionState.copiedAwaitingPaste(expiresAt: Date(timeIntervalSince1970: 100))

        // 第一次点击完整放行（按下 + 抬起），目标应用获得焦点并定位插入光标。
        XCTAssertEqual(
            classifier.handle(.primaryMouseDown(at: 40), settings: settings(.nextDoubleClick), state: &state),
            .pass
        )
        XCTAssertEqual(
            classifier.handle(.primaryMouseUp(at: 40.1), settings: settings(.nextDoubleClick), state: &state),
            .pass
        )
        // 第二次合格点击：在第二次 mouseDown 时决定并抑制，匹配的 mouseUp 也被吞掉，
        // 目标应用只会看到第一次点击。
        XCTAssertEqual(
            classifier.handle(.primaryMouseDown(at: 40.2), settings: settings(.nextDoubleClick), state: &state),
            .suppressAndPaste
        )
        XCTAssertEqual(
            classifier.handle(.primaryMouseUp(at: 40.3), settings: settings(.nextDoubleClick), state: &state),
            .suppressOnly
        )
    }

    func testOrdinaryDoubleClickIsNotSwallowedWhenNoPasteIsArmed() {
        var classifier = GestureClassifier(doubleClickInterval: 0.5)
        var state = InteractionState.idle

        // 未武装复制候选时，普通双击的两次点击（按下+抬起）一律放行。
        XCTAssertEqual(classifier.handle(.primaryMouseDown(at: 10), settings: settings(.nextDoubleClick), state: &state), .pass)
        XCTAssertEqual(classifier.handle(.primaryMouseUp(at: 10.1), settings: settings(.nextDoubleClick), state: &state), .pass)
        XCTAssertEqual(classifier.handle(.primaryMouseDown(at: 10.2), settings: settings(.nextDoubleClick), state: &state), .pass)
        XCTAssertEqual(classifier.handle(.primaryMouseUp(at: 10.3), settings: settings(.nextDoubleClick), state: &state), .pass)
    }

    func testSystemDoubleClickMouseUpProducesCopyCandidate() {
        var classifier = GestureClassifier(doubleClickInterval: 0.5)
        var state = InteractionState.idle

        XCTAssertEqual(
            classifier.handle(
                .primaryMouseDown(at: 10, clickCount: 1),
                settings: settings(.nextDoubleClick),
                state: &state
            ),
            .pass
        )
        XCTAssertEqual(
            classifier.handle(
                .primaryMouseUp(at: 10.1, clickCount: 1),
                settings: settings(.nextDoubleClick),
                state: &state
            ),
            .pass
        )
        XCTAssertEqual(
            classifier.handle(
                .primaryMouseDown(at: 10.2, clickCount: 2),
                settings: settings(.nextDoubleClick),
                state: &state
            ),
            .pass
        )

        XCTAssertEqual(
            classifier.handle(
                .primaryMouseUp(at: 10.3, clickCount: 2),
                settings: settings(.nextDoubleClick),
                state: &state
            ),
            .copyCandidate
        )
    }

    func testSystemTripleClickMouseUpProducesCopyCandidate() {
        var classifier = GestureClassifier(doubleClickInterval: 0.5)
        var state = InteractionState.idle

        XCTAssertEqual(
            classifier.handle(
                .primaryMouseDown(at: 10, clickCount: 3),
                settings: settings(.nextDoubleClick),
                state: &state
            ),
            .pass
        )

        XCTAssertEqual(
            classifier.handle(
                .primaryMouseUp(at: 10.1, clickCount: 3),
                settings: settings(.nextDoubleClick),
                state: &state
            ),
            .copyCandidate
        )
    }

    func testArmedPasteSuppressesSystemDoubleClickMouseUpWithoutCopyCandidate() {
        var classifier = GestureClassifier(doubleClickInterval: 0.5)
        var state = InteractionState.copiedAwaitingPaste(expiresAt: Date(timeIntervalSince1970: 100))

        XCTAssertEqual(
            classifier.handle(
                .primaryMouseDown(at: 40, clickCount: 1),
                settings: settings(.nextDoubleClick),
                state: &state
            ),
            .pass
        )
        XCTAssertEqual(
            classifier.handle(
                .primaryMouseUp(at: 40.1, clickCount: 1),
                settings: settings(.nextDoubleClick),
                state: &state
            ),
            .pass
        )
        XCTAssertEqual(
            classifier.handle(
                .primaryMouseDown(at: 40.2, clickCount: 2),
                settings: settings(.nextDoubleClick),
                state: &state
            ),
            .suppressAndPaste
        )

        XCTAssertEqual(
            classifier.handle(
                .primaryMouseUp(at: 40.3, clickCount: 2),
                settings: settings(.nextDoubleClick),
                state: &state
            ),
            .suppressOnly
        )
    }

    func testExpiredCopyAwaitingPasteDoesNotSuppressSecondClick() {
        var classifier = GestureClassifier(doubleClickInterval: 5)
        var state = InteractionState.copiedAwaitingPaste(expiresAt: Date(timeIntervalSince1970: 100))

        // 两次点击都在双击窗口内，但第二次按下发生在 60 秒过期之后：状态机返回 .ignore，
        // 第二次按下一律放行，不触发粘贴。
        XCTAssertEqual(classifier.handle(.primaryMouseDown(at: 99), settings: settings(.nextDoubleClick), state: &state), .pass)
        XCTAssertEqual(classifier.handle(.primaryMouseUp(at: 99.1), settings: settings(.nextDoubleClick), state: &state), .pass)
        XCTAssertEqual(classifier.handle(.primaryMouseDown(at: 101), settings: settings(.nextDoubleClick), state: &state), .pass)
        XCTAssertEqual(classifier.handle(.primaryMouseUp(at: 101.1), settings: settings(.nextDoubleClick), state: &state), .pass)
    }

    func testSecondClickOutsideDoubleClickIntervalPasses() {
        var classifier = GestureClassifier(doubleClickInterval: 0.5)
        var state = InteractionState.copiedAwaitingPaste(expiresAt: Date(timeIntervalSince1970: 100))

        // 第二次按下超出用户双击间隔：即使复制候选仍有效，也不抑制，状态保持武装。
        XCTAssertEqual(classifier.handle(.primaryMouseDown(at: 40), settings: settings(.nextDoubleClick), state: &state), .pass)
        XCTAssertEqual(classifier.handle(.primaryMouseUp(at: 40.1), settings: settings(.nextDoubleClick), state: &state), .pass)
        XCTAssertEqual(classifier.handle(.primaryMouseDown(at: 41), settings: settings(.nextDoubleClick), state: &state), .pass)
        XCTAssertEqual(classifier.handle(.primaryMouseUp(at: 41.1), settings: settings(.nextDoubleClick), state: &state), .pass)
    }

    func testConfirmActionSuppressesSecondClickAndRequestsConfirmation() {
        var classifier = GestureClassifier(doubleClickInterval: 0.5)
        var state = InteractionState.copiedAwaitingPaste(expiresAt: Date(timeIntervalSince1970: 100))
        var configured = settings(.nextDoubleClick)
        configured.pasteAction = .confirm

        XCTAssertEqual(classifier.handle(.primaryMouseDown(at: 40), settings: configured, state: &state), .pass)
        XCTAssertEqual(classifier.handle(.primaryMouseUp(at: 40.1), settings: configured, state: &state), .pass)
        // 确认模式：第二次按下仍被抑制，但动作是显示确认而非立即粘贴。
        XCTAssertEqual(classifier.handle(.primaryMouseDown(at: 40.2), settings: configured, state: &state), .suppressAndShowConfirmation)
        XCTAssertEqual(classifier.handle(.primaryMouseUp(at: 40.3), settings: configured, state: &state), .suppressOnly)
    }

    // MARK: - Shift + 双击

    func testShiftDoubleClickRequiresShiftModifier() {
        var classifier = GestureClassifier(doubleClickInterval: 0.5)
        var state = InteractionState.idle

        // 未按住 Shift 的双击在 Shift 触发模式下不会被拦截。
        XCTAssertEqual(classifier.handle(.primaryMouseDown(at: 1), settings: settings(.shiftDoubleClick), state: &state), .pass)
        XCTAssertEqual(classifier.handle(.primaryMouseUp(at: 1.1), settings: settings(.shiftDoubleClick), state: &state), .pass)
        XCTAssertEqual(classifier.handle(.primaryMouseDown(at: 1.2), settings: settings(.shiftDoubleClick), state: &state), .pass)
        XCTAssertEqual(classifier.handle(.primaryMouseUp(at: 1.3), settings: settings(.shiftDoubleClick), state: &state), .pass)
    }

    func testShiftDoubleClickPastesWhenShiftIsHeld() {
        var classifier = GestureClassifier(doubleClickInterval: 0.5)
        var state = InteractionState.idle

        // 按住 Shift 的双击在 Shift 触发模式下抑制第二次按下并触发粘贴。
        XCTAssertEqual(
            classifier.handle(.primaryMouseDown(at: 1, modifiers: [.shift]), settings: settings(.shiftDoubleClick), state: &state),
            .pass
        )
        XCTAssertEqual(
            classifier.handle(.primaryMouseUp(at: 1.1, modifiers: [.shift]), settings: settings(.shiftDoubleClick), state: &state),
            .pass
        )
        XCTAssertEqual(
            classifier.handle(.primaryMouseDown(at: 1.2, modifiers: [.shift]), settings: settings(.shiftDoubleClick), state: &state),
            .suppressAndPaste
        )
        XCTAssertEqual(
            classifier.handle(.primaryMouseUp(at: 1.3, modifiers: [.shift]), settings: settings(.shiftDoubleClick), state: &state),
            .suppressOnly
        )
    }

    // MARK: - 拖动结束的复制候选

    func testDragEndProducesCopyCandidate() {
        var classifier = GestureClassifier(doubleClickInterval: 0.5)
        var state = InteractionState.idle

        XCTAssertEqual(
            classifier.handle(.primaryMouseDown(at: 1, location: .zero), settings: settings(.nextDoubleClick), state: &state),
            .pass
        )
        // 主键按下后移动超过拖拽阈值才抬起 → 复制候选。
        let result = classifier.handle(
            .primaryMouseUp(at: 2, location: CGPoint(x: 100, y: 0)),
            settings: settings(.nextDoubleClick),
            state: &state
        )
        XCTAssertEqual(result, GestureResult.copyCandidate)
    }

    func testDragThatCrossesThresholdThenReturnsIsStillCopyCandidate() {
        var classifier = GestureClassifier(doubleClickInterval: 0.5)
        var state = InteractionState.idle

        XCTAssertEqual(
            classifier.handle(.primaryMouseDown(at: 1, location: .zero), settings: settings(.nextDoubleClick), state: &state),
            .pass
        )
        // 拖动过程中越过阈值……
        XCTAssertEqual(
            classifier.handle(.primaryMouseDragged(at: 1.05, location: CGPoint(x: 20, y: 0)), settings: settings(.nextDoubleClick), state: &state),
            .pass
        )
        // ……再回到按下位置附近才抬起：仍是复制候选。
        XCTAssertEqual(
            classifier.handle(.primaryMouseUp(at: 1.1, location: CGPoint(x: 1, y: 0)), settings: settings(.nextDoubleClick), state: &state),
            GestureResult.copyCandidate
        )
    }

    func testDragWithinThresholdDoesNotProduceCopyCandidate() {
        var classifier = GestureClassifier(doubleClickInterval: 0.5)
        var state = InteractionState.idle

        XCTAssertEqual(
            classifier.handle(.primaryMouseDown(at: 1, location: .zero), settings: settings(.nextDoubleClick), state: &state),
            .pass
        )
        XCTAssertEqual(
            classifier.handle(.primaryMouseDragged(at: 1.05, location: CGPoint(x: 2, y: 0)), settings: settings(.nextDoubleClick), state: &state),
            .pass
        )
        // 未越过阈值：普通点击，不产生复制候选。
        XCTAssertEqual(
            classifier.handle(.primaryMouseUp(at: 1.1, location: CGPoint(x: 2, y: 0)), settings: settings(.nextDoubleClick), state: &state),
            .pass
        )
    }

    func testClickWithoutDragDoesNotProduceCopyCandidate() {
        var classifier = GestureClassifier(doubleClickInterval: 0.5)
        var state = InteractionState.idle

        XCTAssertEqual(
            classifier.handle(.primaryMouseDown(at: 1, location: .zero), settings: settings(.nextDoubleClick), state: &state),
            .pass
        )
        // 原地按下抬起是普通点击，不产生复制候选。
        XCTAssertEqual(
            classifier.handle(.primaryMouseUp(at: 1.1, location: .zero), settings: settings(.nextDoubleClick), state: &state),
            .pass
        )
    }

    func testCopyCandidateIsSuspendedDuringConfirmation() {
        var classifier = GestureClassifier(doubleClickInterval: 0.5)
        var state = InteractionState.awaitingConfirmation

        XCTAssertEqual(
            classifier.handle(.primaryMouseDown(at: 1, location: .zero), settings: settings(.nextDoubleClick), state: &state),
            .pass
        )
        // 确认等待期间暂停复制候选：拖动结束仍放行，不交给复制控制器。
        XCTAssertEqual(
            classifier.handle(.primaryMouseUp(at: 2, location: CGPoint(x: 100, y: 0)), settings: settings(.nextDoubleClick), state: &state),
            .pass
        )
    }

    // MARK: - 事件监听适配器（CGEventTapInputMonitor）

    private func makeMouseEvent(_ type: CGEventType, at point: CGPoint = .zero) -> CGEvent {
        CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: point, mouseButton: .left)!
    }

    func testConvertsLeftMouseEventsToInputEvents() throws {
        let event = makeMouseEvent(.leftMouseUp, at: CGPoint(x: 12, y: 34))
        let input = try XCTUnwrap(CGEventTapInputMonitor.convert(event, type: .leftMouseUp))

        XCTAssertEqual(input.kind, .mouseUp)
        XCTAssertEqual(input.location, CGPoint(x: 12, y: 34))
        XCTAssertFalse(input.modifiers.contains(.shift))
    }

    func testConvertsSystemClickCountToInputEvent() throws {
        let event = makeMouseEvent(.leftMouseUp)
        event.setIntegerValueField(.mouseEventClickState, value: 3)

        let input = try XCTUnwrap(CGEventTapInputMonitor.convert(event, type: .leftMouseUp))

        XCTAssertEqual(input.clickCount, 3)
    }

    func testConvertsLeftMouseDraggedEventsToInputEvents() throws {
        let event = makeMouseEvent(.leftMouseDragged, at: CGPoint(x: 5, y: 6))
        let input = try XCTUnwrap(CGEventTapInputMonitor.convert(event, type: .leftMouseDragged))

        XCTAssertEqual(input.kind, .mouseDragged)
        XCTAssertEqual(input.location, CGPoint(x: 5, y: 6))
    }

    func testDoesNotConvertNonMouseEvents() {
        let event = CGEvent(keyboardEventSource: nil, virtualKey: 8, keyDown: true)!
        XCTAssertNil(CGEventTapInputMonitor.convert(event, type: .keyDown))
    }

    func testGeneratedTaggedEventsAreIgnored() {
        let monitor = CGEventTapInputMonitor(secureInput: FakeSecureInput(active: false))
        let event = makeMouseEvent(.leftMouseUp)
        CGKeyboardEventPoster.markGenerated(event)

        var handlerCalled = false
        let passes = monitor.shouldPass(cgEvent: event, type: .leftMouseUp, handler: { _ in
            handlerCalled = true
            return .suppress
        })

        // 带私有生成标记的事件一律放行，且不会交给控制器。
        XCTAssertTrue(passes)
        XCTAssertFalse(handlerCalled)
    }

    func testSecureInputAlwaysPassesAndDoesNotNotifyController() {
        let monitor = CGEventTapInputMonitor(secureInput: FakeSecureInput(active: true))
        let event = makeMouseEvent(.leftMouseUp)

        var handlerCalled = false
        let passes = monitor.shouldPass(cgEvent: event, type: .leftMouseUp, handler: { _ in
            handlerCalled = true
            return .suppress
        })

        // 安全输入开启时事件必须放行，且不得交给控制器。
        XCTAssertTrue(passes)
        XCTAssertFalse(handlerCalled)
    }

    func testSuppressedEventReturnsFalseFromDispatch() {
        let monitor = CGEventTapInputMonitor(secureInput: FakeSecureInput(active: false))
        let event = makeMouseEvent(.leftMouseUp)

        let passes = monitor.shouldPass(cgEvent: event, type: .leftMouseUp, handler: { _ in .suppress })
        XCTAssertFalse(passes)
    }

    func testPassingEventReturnsTrueFromDispatch() {
        let monitor = CGEventTapInputMonitor(secureInput: FakeSecureInput(active: false))
        let event = makeMouseEvent(.leftMouseUp)

        let passes = monitor.shouldPass(cgEvent: event, type: .leftMouseUp, handler: { _ in .pass })
        XCTAssertTrue(passes)
    }

    func testDraggedEventRoutesThroughHandler() {
        let monitor = CGEventTapInputMonitor(secureInput: FakeSecureInput(active: false))
        let event = makeMouseEvent(.leftMouseDragged)

        // 拖动事件也要交给处理器，以便手势判定跟踪拖拽距离。
        XCTAssertFalse(monitor.shouldPass(cgEvent: event, type: .leftMouseDragged, handler: { _ in .suppress }))
        XCTAssertTrue(monitor.shouldPass(cgEvent: event, type: .leftMouseDragged, handler: { _ in .pass }))
    }

    func testTapDisabledRestartsOnceAndNotifies() {
        let monitor = CGEventTapInputMonitor(secureInput: FakeSecureInput(active: false))
        var notifications = 0
        var restartAttempts = 0
        monitor.onTapDisabled = { notifications += 1 }
        // 注入重启用动作替身：不创建真实全局监听，也能观察“只重启一次”的策略。
        monitor.reenableTap = { restartAttempts += 1 }
        let event = makeMouseEvent(.leftMouseUp)

        XCTAssertTrue(monitor.shouldPass(cgEvent: event, type: .tapDisabledByTimeout))
        XCTAssertEqual(monitor.restartCount, 1)
        XCTAssertEqual(restartAttempts, 1)
        XCTAssertEqual(notifications, 1)

        // 第二次被禁用：只尝试过一次重启，不再重启、不再通知。
        XCTAssertTrue(monitor.shouldPass(cgEvent: event, type: .tapDisabledByTimeout))
        XCTAssertEqual(monitor.restartCount, 1)
        XCTAssertEqual(restartAttempts, 1)
        XCTAssertEqual(notifications, 1)
    }

    func testTapDisabledByUserInputAlsoRestartsOnce() {
        let monitor = CGEventTapInputMonitor(secureInput: FakeSecureInput(active: false))
        var notifications = 0
        var restartAttempts = 0
        monitor.onTapDisabled = { notifications += 1 }
        monitor.reenableTap = { restartAttempts += 1 }
        let event = makeMouseEvent(.leftMouseUp)

        XCTAssertTrue(monitor.shouldPass(cgEvent: event, type: .tapDisabledByUserInput))
        XCTAssertEqual(monitor.restartCount, 1)
        XCTAssertEqual(restartAttempts, 1)
        XCTAssertEqual(notifications, 1)
    }

    // MARK: - 测试替身（FakeInputMonitor）

    func testFakeInputMonitorConformsToGlobalInputMonitoring() throws {
        let monitor = FakeInputMonitor()
        var notified = 0
        monitor.onTapDisabled = { notified += 1 }
        monitor.onTapDisabled?()
        XCTAssertEqual(notified, 1)

        var dispositions: [InputDisposition] = []
        try monitor.start { event in
            dispositions.append(.suppress)
            return .suppress
        }
        XCTAssertEqual(monitor.startCount, 1)

        monitor.stop()
        XCTAssertEqual(monitor.stopCount, 1)
    }

    // MARK: - 安全输入客户端（MacSecureInputClient）

    func testSecureInputClientClassifiesSecureTextSubrole() {
        XCTAssertTrue(MacSecureInputClient.isSecureTextSubrole("AXSecureTextField"))
        XCTAssertFalse(MacSecureInputClient.isSecureTextSubrole("AXTextField"))
        XCTAssertFalse(MacSecureInputClient.isSecureTextSubrole(nil))
    }
}

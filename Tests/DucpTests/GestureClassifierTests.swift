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

        // 第一次点击放行，给目标应用获得焦点并定位插入光标。
        XCTAssertEqual(
            classifier.handle(.primaryMouseUp(at: 40), settings: settings(.nextDoubleClick), state: &state),
            .pass
        )
        // 第二次点击在双击窗口内且复制候选仍有效：只抑制这第二次点击并触发粘贴。
        XCTAssertEqual(
            classifier.handle(.primaryMouseUp(at: 40.2), settings: settings(.nextDoubleClick), state: &state),
            .suppressAndPaste
        )
    }

    func testOrdinaryDoubleClickIsNotSwallowedWhenNoPasteIsArmed() {
        var classifier = GestureClassifier(doubleClickInterval: 0.5)
        var state = InteractionState.idle

        // 未武装复制候选时，普通双击一律放行，保持目标应用原有行为。
        XCTAssertEqual(classifier.handle(.primaryMouseUp(at: 10), settings: settings(.nextDoubleClick), state: &state), .pass)
        XCTAssertEqual(classifier.handle(.primaryMouseUp(at: 10.2), settings: settings(.nextDoubleClick), state: &state), .pass)
    }

    func testExpiredCopyAwaitingPasteDoesNotSuppressSecondClick() {
        var classifier = GestureClassifier(doubleClickInterval: 5)
        var state = InteractionState.copiedAwaitingPaste(expiresAt: Date(timeIntervalSince1970: 100))

        // 两次点击都在双击窗口内，但第二次点击发生在 60 秒过期之后：状态机返回 .ignore，
        // 两次点击都放行，不触发粘贴。
        XCTAssertEqual(classifier.handle(.primaryMouseUp(at: 99), settings: settings(.nextDoubleClick), state: &state), .pass)
        XCTAssertEqual(classifier.handle(.primaryMouseUp(at: 101), settings: settings(.nextDoubleClick), state: &state), .pass)
    }

    func testSecondClickOutsideDoubleClickIntervalPasses() {
        var classifier = GestureClassifier(doubleClickInterval: 0.5)
        var state = InteractionState.copiedAwaitingPaste(expiresAt: Date(timeIntervalSince1970: 100))

        // 第二次点击超出用户双击间隔：即使复制候选仍有效，也不抑制，状态保持武装。
        XCTAssertEqual(classifier.handle(.primaryMouseUp(at: 40), settings: settings(.nextDoubleClick), state: &state), .pass)
        XCTAssertEqual(classifier.handle(.primaryMouseUp(at: 41), settings: settings(.nextDoubleClick), state: &state), .pass)
    }

    func testConfirmActionSuppressesSecondClickAndRequestsConfirmation() {
        var classifier = GestureClassifier(doubleClickInterval: 0.5)
        var state = InteractionState.copiedAwaitingPaste(expiresAt: Date(timeIntervalSince1970: 100))
        var configured = settings(.nextDoubleClick)
        configured.pasteAction = .confirm

        XCTAssertEqual(classifier.handle(.primaryMouseUp(at: 40), settings: configured, state: &state), .pass)
        // 确认模式：仍抑制第二次点击，但动作是显示确认而非立即粘贴。
        XCTAssertEqual(classifier.handle(.primaryMouseUp(at: 40.2), settings: configured, state: &state), .suppressAndShowConfirmation)
    }

    // MARK: - Shift + 双击

    func testShiftDoubleClickRequiresShiftModifier() {
        var classifier = GestureClassifier(doubleClickInterval: 0.5)
        var state = InteractionState.idle

        // 未按住 Shift 的双击在 Shift 触发模式下不会被拦截。
        XCTAssertEqual(classifier.handle(.primaryMouseUp(at: 1), settings: settings(.shiftDoubleClick), state: &state), .pass)
        XCTAssertEqual(classifier.handle(.primaryMouseUp(at: 1.2), settings: settings(.shiftDoubleClick), state: &state), .pass)
    }

    func testShiftDoubleClickPastesWhenShiftIsHeld() {
        var classifier = GestureClassifier(doubleClickInterval: 0.5)
        var state = InteractionState.idle

        // 按住 Shift 的双击在 Shift 触发模式下抑制第二次点击并触发粘贴。
        XCTAssertEqual(
            classifier.handle(.primaryMouseUp(at: 1, modifiers: [.shift]), settings: settings(.shiftDoubleClick), state: &state),
            .pass
        )
        XCTAssertEqual(
            classifier.handle(.primaryMouseUp(at: 1.2, modifiers: [.shift]), settings: settings(.shiftDoubleClick), state: &state),
            .suppressAndPaste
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

    // MARK: - 输入事件模型

    func testInputModifiersMapsCGEventFlags() {
        let flags: CGEventFlags = [.maskShift, .maskCommand, .maskAlternate]
        let modifiers = InputModifiers(cgEventFlags: flags)

        XCTAssertTrue(modifiers.contains(.shift))
        XCTAssertTrue(modifiers.contains(.command))
        XCTAssertTrue(modifiers.contains(.option))
        XCTAssertFalse(modifiers.contains(.control))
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

    func testTapDisabledRestartsOnceAndNotifies() {
        let monitor = CGEventTapInputMonitor(secureInput: FakeSecureInput(active: false))
        var notifications = 0
        monitor.onTapDisabled = { notifications += 1 }
        let event = makeMouseEvent(.leftMouseUp)

        XCTAssertTrue(monitor.shouldPass(cgEvent: event, type: .tapDisabledByTimeout))
        XCTAssertEqual(monitor.restartCount, 1)
        XCTAssertEqual(notifications, 1)

        // 第二次被禁用：只尝试过一次重启，不再重启、不再通知。
        XCTAssertTrue(monitor.shouldPass(cgEvent: event, type: .tapDisabledByTimeout))
        XCTAssertEqual(monitor.restartCount, 1)
        XCTAssertEqual(notifications, 1)
    }

    func testTapDisabledByUserInputAlsoRestartsOnce() {
        let monitor = CGEventTapInputMonitor(secureInput: FakeSecureInput(active: false))
        var notifications = 0
        monitor.onTapDisabled = { notifications += 1 }
        let event = makeMouseEvent(.leftMouseUp)

        XCTAssertTrue(monitor.shouldPass(cgEvent: event, type: .tapDisabledByUserInput))
        XCTAssertEqual(monitor.restartCount, 1)
        XCTAssertEqual(notifications, 1)
    }

    // MARK: - 安全输入客户端（MacSecureInputClient）

    func testSecureInputClientClassifiesSecureTextSubrole() {
        XCTAssertTrue(MacSecureInputClient.isSecureTextSubrole("AXSecureTextField"))
        XCTAssertFalse(MacSecureInputClient.isSecureTextSubrole("AXTextField"))
        XCTAssertFalse(MacSecureInputClient.isSecureTextSubrole(nil))
    }
}

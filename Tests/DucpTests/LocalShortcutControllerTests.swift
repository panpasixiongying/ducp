import AppKit
import XCTest
@testable import Ducp

@MainActor
final class LocalShortcutControllerTests: XCTestCase {
    func testMatchingShortcutTriggersOnceAndConsumesEvent() {
        let monitor = FakeLocalKeyEventMonitor()
        let controller = LocalShortcutController(eventMonitor: monitor)
        var matchCount = 0
        controller.start(shortcut: .defaultOptionV) { matchCount += 1 }
        XCTAssertTrue(monitor.emit(LocalKeyEvent(keyCode: 9, modifierFlags: ShortcutModifiers.option.rawValue, keyLabel: "V", isEscape: false)))
        XCTAssertEqual(matchCount, 1)
    }

    func testRecordingStoresNextModifiedKey() {
        let monitor = FakeLocalKeyEventMonitor()
        let controller = LocalShortcutController(eventMonitor: monitor)
        var recorded: ClipboardShortcut?
        controller.beginRecording(onRecorded: { recorded = $0 }, onCancelled: {})
        XCTAssertTrue(monitor.emit(LocalKeyEvent(keyCode: 12, modifierFlags: ShortcutModifiers.command.rawValue, keyLabel: "Q", isEscape: false)))
        XCTAssertEqual(recorded, ClipboardShortcut(keyCode: 12, modifierFlags: ShortcutModifiers.command.rawValue, keyLabel: "Q"))
    }

    func testRecordingReusesExistingLocalHandler() {
        let monitor = FakeLocalKeyEventMonitor()
        let controller = LocalShortcutController(eventMonitor: monitor)
        controller.start(shortcut: .defaultOptionV, onMatch: {})

        controller.beginRecording(onRecorded: { _ in }, onCancelled: {})

        XCTAssertEqual(monitor.startCount, 1)
        XCTAssertEqual(monitor.stopCount, 0)
    }

    func testRecordingRejectsUnmodifiedKeyAndKeepsWaiting() {
        let monitor = FakeLocalKeyEventMonitor()
        let controller = LocalShortcutController(eventMonitor: monitor)
        var recorded: ClipboardShortcut?
        controller.beginRecording(onRecorded: { recorded = $0 }, onCancelled: {})
        XCTAssertTrue(monitor.emit(LocalKeyEvent(keyCode: 12, modifierFlags: 0, keyLabel: "Q", isEscape: false)))
        XCTAssertNil(recorded)
        XCTAssertTrue(monitor.emit(LocalKeyEvent(keyCode: 13, modifierFlags: ShortcutModifiers.shift.rawValue, keyLabel: "W", isEscape: false)))
        XCTAssertNotNil(recorded)
    }

    func testEscapeCancelsRecording() {
        let monitor = FakeLocalKeyEventMonitor()
        let controller = LocalShortcutController(eventMonitor: monitor)
        var cancelled = false
        controller.beginRecording(onRecorded: { _ in }, onCancelled: { cancelled = true })
        XCTAssertTrue(monitor.emit(LocalKeyEvent(keyCode: 53, modifierFlags: 0, keyLabel: "", isEscape: true)))
        XCTAssertTrue(cancelled)
    }

    func testStopRemovesLocalHandler() {
        let monitor = FakeLocalKeyEventMonitor()
        let controller = LocalShortcutController(eventMonitor: monitor)
        controller.start(shortcut: .defaultOptionV, onMatch: {})
        controller.stop()
        XCTAssertFalse(monitor.emit(LocalKeyEvent(keyCode: 9, modifierFlags: ShortcutModifiers.option.rawValue, keyLabel: "V", isEscape: false)))
    }

    func testAppKitModifierFlagsAreNormalizedForShortcuts() throws {
        let event = try XCTUnwrap(NSEvent.keyEvent(
            with: .keyDown,
            location: .zero,
            modifierFlags: [.command, .option, .control, .shift],
            timestamp: 0,
            windowNumber: 0,
            context: nil,
            characters: "V",
            charactersIgnoringModifiers: "V",
            isARepeat: false,
            keyCode: 9
        ))

        XCTAssertEqual(
            LocalKeyEvent(event: event),
            LocalKeyEvent(
                keyCode: 9,
                modifierFlags: ShortcutModifiers.all.rawValue,
                keyLabel: "V",
                isEscape: false
            )
        )
    }
}

private final class FakeLocalKeyEventMonitor: LocalKeyEventMonitoring {
    private var handler: ((LocalKeyEvent) -> Bool)?
    private(set) var startCount = 0
    private(set) var stopCount = 0

    func start(_ handler: @escaping (LocalKeyEvent) -> Bool) {
        startCount += 1
        self.handler = handler
    }

    func stop() {
        stopCount += 1
        handler = nil
    }

    func emit(_ event: LocalKeyEvent) -> Bool {
        handler?(event) ?? false
    }
}

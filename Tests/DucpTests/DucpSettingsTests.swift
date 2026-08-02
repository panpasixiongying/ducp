import XCTest
@testable import Ducp

final class DucpSettingsTests: XCTestCase {
    func testDefaultsUseSafeKeyContentAndNextDoubleClick() {
        let store = SettingsStore(defaults: UserDefaults(suiteName: UUID().uuidString)!)

        XCTAssertEqual(store.settings, DucpSettings(
            isEnabled: false,
            pasteTrigger: .nextDoubleClick,
            pasteAction: .immediate,
            textStrategy: .keyContent,
            isClipboardHistoryEnabled: false,
            clipboardHistoryLimit: 20,
            clipboardShortcut: .defaultOptionV
        ))
    }

    func testWritesAndReadsEverySetting() {
        let defaults = UserDefaults(suiteName: UUID().uuidString)!
        let store = SettingsStore(defaults: defaults)
        store.settings = DucpSettings(
            isEnabled: true,
            pasteTrigger: .shiftDoubleClick,
            pasteAction: .confirm,
            textStrategy: .entireSelection,
            isClipboardHistoryEnabled: true,
            clipboardHistoryLimit: 37,
            clipboardShortcut: ClipboardShortcut(
                keyCode: 12,
                modifierFlags: ShortcutModifiers.command.rawValue,
                keyLabel: "Q"
            )
        )

        XCTAssertEqual(SettingsStore(defaults: defaults).settings, store.settings)
    }

    func testLoadingZeroClipboardHistoryLimitClampsToOne() {
        let defaults = UserDefaults(suiteName: UUID().uuidString)!
        defaults.set(0, forKey: "ducp.clipboardHistoryLimit")

        XCTAssertEqual(SettingsStore(defaults: defaults).settings.clipboardHistoryLimit, 1)
    }

    func testLoadingLargeClipboardHistoryLimitClampsToOneHundred() {
        let defaults = UserDefaults(suiteName: UUID().uuidString)!
        defaults.set(101, forKey: "ducp.clipboardHistoryLimit")

        XCTAssertEqual(SettingsStore(defaults: defaults).settings.clipboardHistoryLimit, 100)
    }
}

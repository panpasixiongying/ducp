import XCTest
@testable import Ducp

final class DucpSettingsTests: XCTestCase {
    func testDefaultsUseSafeKeyContentAndNextDoubleClick() {
        let store = SettingsStore(defaults: UserDefaults(suiteName: UUID().uuidString)!)

        XCTAssertEqual(store.settings, DucpSettings(
            isEnabled: false,
            pasteTrigger: .nextDoubleClick,
            pasteAction: .immediate,
            textStrategy: .keyContent
        ))
    }

    func testWritesAndReadsEverySetting() {
        let defaults = UserDefaults(suiteName: UUID().uuidString)!
        let store = SettingsStore(defaults: defaults)
        store.settings = DucpSettings(
            isEnabled: true,
            pasteTrigger: .shiftDoubleClick,
            pasteAction: .confirm,
            textStrategy: .entireSelection
        )

        XCTAssertEqual(SettingsStore(defaults: defaults).settings, store.settings)
    }
}

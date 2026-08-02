import XCTest
@testable import Ducp

final class ClipboardShortcutTests: XCTestCase {
    func testDefaultIsOptionV() {
        XCTAssertEqual(
            ClipboardShortcut.defaultOptionV,
            ClipboardShortcut(keyCode: 9, modifierFlags: ShortcutModifiers.option.rawValue, keyLabel: "V")
        )
    }

    func testShortcutRoundTripsThroughCodable() throws {
        let original = ClipboardShortcut(
            keyCode: 12,
            modifierFlags: ShortcutModifiers.command.rawValue,
            keyLabel: "Q"
        )

        let data = try JSONEncoder().encode(original)

        XCTAssertEqual(try JSONDecoder().decode(ClipboardShortcut.self, from: data), original)
    }

    func testShortcutMatchesExactKeyAndModifiers() {
        let shortcut = ClipboardShortcut(
            keyCode: 9,
            modifierFlags: ShortcutModifiers.option.rawValue,
            keyLabel: "V"
        )

        XCTAssertTrue(shortcut.matches(keyCode: 9, modifierFlags: ShortcutModifiers.option.rawValue))
        XCTAssertFalse(shortcut.matches(keyCode: 8, modifierFlags: ShortcutModifiers.option.rawValue))
        XCTAssertFalse(shortcut.matches(keyCode: 9, modifierFlags: ShortcutModifiers.command.rawValue))
    }

    func testShortcutIgnoresUnrecognizedModifierBitsWhenMatching() {
        let shortcut = ClipboardShortcut(
            keyCode: 9,
            modifierFlags: ShortcutModifiers.option.rawValue,
            keyLabel: "V"
        )

        XCTAssertTrue(shortcut.matches(keyCode: 9, modifierFlags: ShortcutModifiers.option.rawValue | (1 << 31)))
    }

    func testDecodedShortcutNormalizesUnrecognizedModifierBits() throws {
        let data = Data(#"{"keyCode":9,"modifierFlags":2147483650,"keyLabel":"V"}"#.utf8)

        let shortcut = try JSONDecoder().decode(ClipboardShortcut.self, from: data)

        XCTAssertTrue(shortcut.matches(keyCode: 9, modifierFlags: ShortcutModifiers.option.rawValue))
    }

    func testShortcutRequiresAtLeastOneModifier() {
        XCTAssertFalse(ClipboardShortcut(keyCode: 9, modifierFlags: 0, keyLabel: "V").hasModifier)
        XCTAssertTrue(
            ClipboardShortcut(
                keyCode: 9,
                modifierFlags: ShortcutModifiers.shift.rawValue,
                keyLabel: "V"
            ).hasModifier
        )
    }
}

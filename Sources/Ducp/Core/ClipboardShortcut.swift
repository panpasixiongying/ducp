import Foundation

struct ShortcutModifiers: OptionSet, Codable, Equatable {
    let rawValue: UInt

    static let command = Self(rawValue: 1 << 0)
    static let option = Self(rawValue: 1 << 1)
    static let control = Self(rawValue: 1 << 2)
    static let shift = Self(rawValue: 1 << 3)
    static let all: Self = [.command, .option, .control, .shift]

    static func normalized(_ rawValue: UInt) -> Self {
        Self(rawValue: rawValue).intersection(.all)
    }
}

struct ClipboardShortcut: Codable, Equatable {
    let keyCode: UInt16
    let modifierFlags: UInt
    let keyLabel: String

    static let defaultOptionV = ClipboardShortcut(
        keyCode: 9,
        modifierFlags: ShortcutModifiers.option.rawValue,
        keyLabel: "V"
    )

    init(keyCode: UInt16, modifierFlags: UInt, keyLabel: String) {
        self.keyCode = keyCode
        self.modifierFlags = ShortcutModifiers.normalized(modifierFlags).rawValue
        self.keyLabel = keyLabel
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            keyCode: try container.decode(UInt16.self, forKey: .keyCode),
            modifierFlags: try container.decode(UInt.self, forKey: .modifierFlags),
            keyLabel: try container.decode(String.self, forKey: .keyLabel)
        )
    }

    var displayName: String {
        let modifiers = ShortcutModifiers(rawValue: modifierFlags)
        var parts: [String] = []
        if modifiers.contains(.command) { parts.append("⌘") }
        if modifiers.contains(.option) { parts.append("⌥") }
        if modifiers.contains(.control) { parts.append("⌃") }
        if modifiers.contains(.shift) { parts.append("⇧") }
        parts.append(keyLabel.isEmpty ? "键码 \(keyCode)" : keyLabel)
        return parts.joined()
    }

    var hasModifier: Bool {
        modifierFlags & ShortcutModifiers.all.rawValue != 0
    }

    func matches(keyCode: UInt16, modifierFlags: UInt) -> Bool {
        self.keyCode == keyCode
            && self.modifierFlags == ShortcutModifiers.normalized(modifierFlags).rawValue
    }
}

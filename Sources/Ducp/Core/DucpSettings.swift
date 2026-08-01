import Foundation

enum PasteTrigger: String, CaseIterable, Codable {
    case nextDoubleClick
    case shiftDoubleClick
}

enum PasteAction: String, CaseIterable, Codable {
    case immediate
    case confirm
}

enum TextStrategy: String, CaseIterable, Codable {
    case keyContent
    case entireSelection
}

struct DucpSettings: Equatable, Codable {
    var isEnabled: Bool
    var pasteTrigger: PasteTrigger
    var pasteAction: PasteAction
    var textStrategy: TextStrategy
}

final class SettingsStore {
    private enum Key {
        static let isEnabled = "ducp.isEnabled"
        static let pasteTrigger = "ducp.pasteTrigger"
        static let pasteAction = "ducp.pasteAction"
        static let textStrategy = "ducp.textStrategy"
    }

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    var settings: DucpSettings {
        get {
            DucpSettings(
                isEnabled: defaults.object(forKey: Key.isEnabled) as? Bool ?? false,
                pasteTrigger: PasteTrigger(rawValue: defaults.string(forKey: Key.pasteTrigger) ?? "") ?? .nextDoubleClick,
                pasteAction: PasteAction(rawValue: defaults.string(forKey: Key.pasteAction) ?? "") ?? .immediate,
                textStrategy: TextStrategy(rawValue: defaults.string(forKey: Key.textStrategy) ?? "") ?? .keyContent
            )
        }
        set {
            defaults.set(newValue.isEnabled, forKey: Key.isEnabled)
            defaults.set(newValue.pasteTrigger.rawValue, forKey: Key.pasteTrigger)
            defaults.set(newValue.pasteAction.rawValue, forKey: Key.pasteAction)
            defaults.set(newValue.textStrategy.rawValue, forKey: Key.textStrategy)
        }
    }
}

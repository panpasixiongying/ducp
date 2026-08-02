import Combine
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
    var isClipboardHistoryEnabled: Bool = false
    var clipboardHistoryLimit: Int = 20
    var clipboardShortcut: ClipboardShortcut = .defaultOptionV
}

/// 持久化设置存储。是启用状态与三项设置的单一事实来源：菜单栏界面写入这里，
/// `DucpCoordinator` 在每次事件判定时从这里读取当前设置。
///
/// 遵循 `ObservableObject` 以便 SwiftUI 通过 `@ObservedObject` 绑定到同一份设置，
/// 而不在视图里复制一份 `DucpSettings`。
final class SettingsStore: ObservableObject {
    private enum Key {
        static let isEnabled = "ducp.isEnabled"
        static let pasteTrigger = "ducp.pasteTrigger"
        static let pasteAction = "ducp.pasteAction"
        static let textStrategy = "ducp.textStrategy"
        static let isClipboardHistoryEnabled = "ducp.isClipboardHistoryEnabled"
        static let clipboardHistoryLimit = "ducp.clipboardHistoryLimit"
        static let clipboardShortcut = "ducp.clipboardShortcut"
    }

    private let defaults: UserDefaults

    @Published var settings: DucpSettings {
        didSet {
            var normalizedSettings = settings
            normalizedSettings.clipboardHistoryLimit = Self.normalizedClipboardHistoryLimit(
                normalizedSettings.clipboardHistoryLimit
            )
            if !normalizedSettings.clipboardShortcut.hasModifier {
                normalizedSettings.clipboardShortcut = oldValue.clipboardShortcut.hasModifier
                    ? oldValue.clipboardShortcut
                    : .defaultOptionV
            }
            if normalizedSettings != settings {
                settings = normalizedSettings
                return
            }
            defaults.set(settings.isEnabled, forKey: Key.isEnabled)
            defaults.set(settings.pasteTrigger.rawValue, forKey: Key.pasteTrigger)
            defaults.set(settings.pasteAction.rawValue, forKey: Key.pasteAction)
            defaults.set(settings.textStrategy.rawValue, forKey: Key.textStrategy)
            defaults.set(settings.isClipboardHistoryEnabled, forKey: Key.isClipboardHistoryEnabled)
            defaults.set(settings.clipboardHistoryLimit, forKey: Key.clipboardHistoryLimit)
            if let shortcutData = try? JSONEncoder().encode(settings.clipboardShortcut) {
                defaults.set(shortcutData, forKey: Key.clipboardShortcut)
            }
        }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.settings = Self.load(from: defaults)
    }

    private static func load(from defaults: UserDefaults) -> DucpSettings {
        DucpSettings(
            isEnabled: defaults.object(forKey: Key.isEnabled) as? Bool ?? false,
            pasteTrigger: PasteTrigger(rawValue: defaults.string(forKey: Key.pasteTrigger) ?? "") ?? .nextDoubleClick,
            pasteAction: PasteAction(rawValue: defaults.string(forKey: Key.pasteAction) ?? "") ?? .immediate,
            textStrategy: TextStrategy(rawValue: defaults.string(forKey: Key.textStrategy) ?? "") ?? .keyContent,
            isClipboardHistoryEnabled: defaults.object(forKey: Key.isClipboardHistoryEnabled) as? Bool ?? false,
            clipboardHistoryLimit: normalizedClipboardHistoryLimit(
                defaults.object(forKey: Key.clipboardHistoryLimit) as? Int ?? 20
            ),
            clipboardShortcut: loadClipboardShortcut(from: defaults)
        )
    }

    private static func loadClipboardShortcut(from defaults: UserDefaults) -> ClipboardShortcut {
        guard
            let data = defaults.data(forKey: Key.clipboardShortcut),
            let shortcut = try? JSONDecoder().decode(ClipboardShortcut.self, from: data),
            shortcut.hasModifier
        else {
            return .defaultOptionV
        }
        return shortcut
    }

    private static func normalizedClipboardHistoryLimit(_ value: Int) -> Int {
        min(max(value, 1), 100)
    }
}

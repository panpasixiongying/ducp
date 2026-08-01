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
    }

    private let defaults: UserDefaults

    @Published var settings: DucpSettings {
        didSet {
            defaults.set(settings.isEnabled, forKey: Key.isEnabled)
            defaults.set(settings.pasteTrigger.rawValue, forKey: Key.pasteTrigger)
            defaults.set(settings.pasteAction.rawValue, forKey: Key.pasteAction)
            defaults.set(settings.textStrategy.rawValue, forKey: Key.textStrategy)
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
            textStrategy: TextStrategy(rawValue: defaults.string(forKey: Key.textStrategy) ?? "") ?? .keyContent
        )
    }
}

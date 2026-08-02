import AppKit

struct LocalKeyEvent: Equatable {
    let keyCode: UInt16
    let modifierFlags: UInt
    let keyLabel: String
    let isEscape: Bool

    init(keyCode: UInt16, modifierFlags: UInt, keyLabel: String, isEscape: Bool) {
        self.keyCode = keyCode
        self.modifierFlags = modifierFlags
        self.keyLabel = keyLabel
        self.isEscape = isEscape
    }

    init(event: NSEvent) {
        self.init(
            keyCode: event.keyCode,
            modifierFlags: ShortcutModifiers.fromNSEvent(event.modifierFlags).rawValue,
            keyLabel: event.charactersIgnoringModifiers?.uppercased() ?? "",
            isEscape: event.keyCode == 53
        )
    }
}

protocol LocalKeyEventMonitoring: AnyObject {
    func start(_ handler: @escaping (LocalKeyEvent) -> Bool)
    func stop()
}

@MainActor
final class LocalShortcutController {
    private struct MatchingConfiguration {
        let shortcut: ClipboardShortcut
        let onMatch: () -> Void
    }

    private enum Mode {
        case idle
        case matching(MatchingConfiguration)
        case recording(
            onRecorded: (ClipboardShortcut) -> Void,
            onCancelled: () -> Void
        )
    }

    private let eventMonitor: LocalKeyEventMonitoring
    private var mode: Mode = .idle
    private var matchingConfiguration: MatchingConfiguration?
    private var isMonitoring = false

    init(eventMonitor: LocalKeyEventMonitoring) {
        self.eventMonitor = eventMonitor
    }

    convenience init() {
        self.init(eventMonitor: NSEventLocalKeyEventMonitor())
    }

    func start(shortcut: ClipboardShortcut, onMatch: @escaping () -> Void) {
        stop()
        let configuration = MatchingConfiguration(shortcut: shortcut, onMatch: onMatch)
        matchingConfiguration = configuration
        mode = .matching(configuration)
        installMonitor()
    }

    func stop() {
        if isMonitoring {
            eventMonitor.stop()
            isMonitoring = false
        }
        mode = .idle
        matchingConfiguration = nil
    }

    func beginRecording(
        onRecorded: @escaping (ClipboardShortcut) -> Void,
        onCancelled: @escaping () -> Void
    ) {
        mode = .recording(onRecorded: onRecorded, onCancelled: onCancelled)
        installMonitor()
    }

    func cancelRecording() {
        guard case let .recording(_, onCancelled) = mode else { return }
        finishRecording()
        onCancelled()
    }

    private func installMonitor() {
        guard !isMonitoring else { return }
        eventMonitor.start { [weak self] event in
            guard let self else { return false }
            return self.handle(event)
        }
        isMonitoring = true
    }

    private func handle(_ event: LocalKeyEvent) -> Bool {
        switch mode {
        case .idle:
            return false

        case let .matching(configuration):
            guard configuration.shortcut.matches(
                keyCode: event.keyCode,
                modifierFlags: event.modifierFlags
            ) else { return false }
            configuration.onMatch()
            return true

        case let .recording(onRecorded, onCancelled):
            if event.isEscape {
                finishRecording()
                onCancelled()
                return true
            }

            let modifiers = ShortcutModifiers.normalized(event.modifierFlags)
            guard !modifiers.isEmpty else { return true }

            let shortcut = ClipboardShortcut(
                keyCode: event.keyCode,
                modifierFlags: modifiers.rawValue,
                keyLabel: event.keyLabel
            )
            finishRecording()
            onRecorded(shortcut)
            return true
        }
    }

    private func finishRecording() {
        if let matchingConfiguration {
            mode = .matching(matchingConfiguration)
        } else {
            mode = .idle
            if isMonitoring {
                eventMonitor.stop()
                isMonitoring = false
            }
        }
    }
}

private final class NSEventLocalKeyEventMonitor: LocalKeyEventMonitoring {
    private var monitor: Any?

    func start(_ handler: @escaping (LocalKeyEvent) -> Bool) {
        stop()
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let value = LocalKeyEvent(event: event)
            return handler(value) ? nil : event
        }
    }

    func stop() {
        if let monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
        }
    }
}

private extension ShortcutModifiers {
    static func fromNSEvent(_ flags: NSEvent.ModifierFlags) -> Self {
        var modifiers: Self = []
        if flags.contains(.command) { modifiers.insert(.command) }
        if flags.contains(.option) { modifiers.insert(.option) }
        if flags.contains(.control) { modifiers.insert(.control) }
        if flags.contains(.shift) { modifiers.insert(.shift) }
        return modifiers
    }
}

import Foundation

enum PasteDecision: Equatable {
    case paste
    case ignore
}

struct PasteRequest: Equatable {
    let action: PasteAction
}

enum InteractionState: Equatable {
    case idle
    case copiedAwaitingPaste(expiresAt: Date)
    case awaitingConfirmation

    mutating func recordSuccessfulCopy(at date: Date) {
        self = .copiedAwaitingPaste(expiresAt: date.addingTimeInterval(60))
    }

    mutating func decisionForDoubleClick(trigger: PasteTrigger, at date: Date) -> PasteDecision {
        guard self != .awaitingConfirmation else {
            return .ignore
        }

        switch trigger {
        case .shiftDoubleClick:
            self = .idle
            return .paste
        case .nextDoubleClick:
            guard case let .copiedAwaitingPaste(expiresAt) = self, date < expiresAt else {
                self = .idle
                return .ignore
            }

            self = .idle
            return .paste
        }
    }

    mutating func beginConfirmation() {
        self = .awaitingConfirmation
    }

    mutating func resolveConfirmation(paste: Bool) {
        self = .idle
    }

    var suspendsCopyMonitoring: Bool {
        self == .awaitingConfirmation
    }
}

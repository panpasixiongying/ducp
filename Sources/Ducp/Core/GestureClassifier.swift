import CoreGraphics
import Foundation

/// 输入事件的处理结果：原样放行，或吞掉该事件。
enum InputDisposition: Equatable {
    case pass
    case suppress
}

/// 手势判定后的动作类型，供 `DucpCoordinator` 决定复制、显示确认或发送粘贴。
enum GestureOutcome: Equatable {
    case none
    case copyCandidate
    case paste
    case showConfirmation
}

/// 一次输入事件的完整判定结果：事件本身如何处理 + 协调器应采取的动作。
struct GestureResult: Equatable {
    let disposition: InputDisposition
    let outcome: GestureOutcome

    static let pass = GestureResult(disposition: .pass, outcome: .none)
    static let suppressAndPaste = GestureResult(disposition: .suppress, outcome: .paste)
    static let suppressAndShowConfirmation = GestureResult(disposition: .suppress, outcome: .showConfirmation)
    static let copyCandidate = GestureResult(disposition: .pass, outcome: .copyCandidate)
}

/// 纯手势判定：根据设置与交互状态，判定普通点击、双击拦截与拖动复制候选。
///
/// 双击间隔与双击距离由调用方注入——协调器把用户在 macOS 设置中的双击间隔
/// （`NSEvent.doubleClickInterval`）传入，而不是使用固定时长。只有符合所选触发
/// 模式的第二次点击才被抑制；普通双击、未触发模式、复制候选已过期或确认等待期间
/// 一律放行。
struct GestureClassifier {
    var doubleClickInterval: TimeInterval
    var doubleClickDistance: CGFloat
    var dragThreshold: CGFloat

    private struct Click: Equatable {
        let time: TimeInterval
        let location: CGPoint
        let modifiers: InputModifiers
    }

    private var lastClick: Click?
    private var lastMouseDown: Click?

    init(
        doubleClickInterval: TimeInterval,
        doubleClickDistance: CGFloat = 6,
        dragThreshold: CGFloat = 3
    ) {
        self.doubleClickInterval = doubleClickInterval
        self.doubleClickDistance = doubleClickDistance
        self.dragThreshold = dragThreshold
    }

    mutating func handle(
        _ event: InputEvent,
        settings: DucpSettings,
        state: inout InteractionState
    ) -> GestureResult {
        switch event.kind {
        case .mouseDown:
            lastMouseDown = Click(time: event.timestamp, location: event.location, modifiers: event.modifiers)
            return .pass

        case .mouseUp:
            return handlePrimaryMouseUp(
                time: event.timestamp,
                location: event.location,
                modifiers: event.modifiers,
                settings: settings,
                state: &state
            )
        }
    }

    private mutating func handlePrimaryMouseUp(
        time: TimeInterval,
        location: CGPoint,
        modifiers: InputModifiers,
        settings: DucpSettings,
        state: inout InteractionState
    ) -> GestureResult {
        let click = Click(time: time, location: location, modifiers: modifiers)

        // 拖动结束：主键按下后移动超过拖拽阈值才抬起 → 复制候选。
        if let down = lastMouseDown {
            lastMouseDown = nil
            if Self.distance(down.location, location) > dragThreshold {
                // 拖动结束不构成后续双击的“第一次点击”，清空以免误判。
                lastClick = nil
                // 确认等待期间暂停复制候选：拖动结束原样放行，不交给复制控制器。
                guard !state.suspendsCopyMonitoring else { return .pass }
                return .copyCandidate
            }
        }

        // 双击检测：仅当第二次点击在间隔与距离内才可能被拦截。
        if let previous = lastClick,
           time - previous.time <= doubleClickInterval,
           Self.distance(previous.location, location) <= doubleClickDistance {
            switch settings.pasteTrigger {
            case .nextDoubleClick:
                let decision = state.decisionForDoubleClick(
                    trigger: .nextDoubleClick,
                    at: Date(timeIntervalSince1970: time)
                )
                lastClick = click
                guard decision == .paste else { return .pass }
                return settings.pasteAction == .confirm ? .suppressAndShowConfirmation : .suppressAndPaste

            case .shiftDoubleClick:
                // 只有按住 Shift 的第二次点击才被拦截；不消耗状态、不触发。
                guard modifiers.contains(.shift) else {
                    lastClick = click
                    return .pass
                }
                let decision = state.decisionForDoubleClick(
                    trigger: .shiftDoubleClick,
                    at: Date(timeIntervalSince1970: time)
                )
                lastClick = click
                guard decision == .paste else { return .pass }
                return settings.pasteAction == .confirm ? .suppressAndShowConfirmation : .suppressAndPaste
            }
        }

        lastClick = click
        return .pass
    }

    private static func distance(_ a: CGPoint, _ b: CGPoint) -> CGFloat {
        CGFloat(hypot(Double(a.x - b.x), Double(a.y - b.y)))
    }
}

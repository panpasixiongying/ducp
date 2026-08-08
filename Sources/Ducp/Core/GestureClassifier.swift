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
    static let suppressOnly = GestureResult(disposition: .suppress, outcome: .none)
    static let copyCandidate = GestureResult(disposition: .pass, outcome: .copyCandidate)
}

/// 纯手势判定：根据设置与交互状态，判定普通点击、双击拦截与拖动复制候选。
///
/// 双击间隔与双击距离由调用方注入——协调器把用户在 macOS 设置中的双击间隔
/// （`NSEvent.doubleClickInterval`）传入，而不是使用固定时长。
///
/// 双击拦截发生在**第二次点击的 `mouseDown`**：只有在间隔与距离内、且状态机返回
/// `.paste` 时才抑制这一次按下（返回 `.suppressAndPaste` / `.suppressAndShowConfirmation`），
/// 并记录“下一次抬起也要吞掉”，让目标应用只看到第一次点击。普通双击、未触发模式、
/// 复制候选已过期或确认等待期间一律放行。
///
/// 拖动复制候选跟踪 `mouseDragged` 期间指针相对按下位置的最远距离：即使拖出阈值后
/// 又回到按下位置附近才抬起，仍算拖动（复制候选）。
struct GestureClassifier {
    var doubleClickInterval: TimeInterval
    var doubleClickDistance: CGFloat
    var dragThreshold: CGFloat

    private struct Click: Equatable {
        let time: TimeInterval
        let location: CGPoint
        let modifiers: InputModifiers
    }

    /// 上一次点击的按下事件，作为下一次双击判定的“第一次点击”。
    private var lastClick: Click?
    /// 当前按下事件，用于拖动距离跟踪；在抬起时清空。
    private var lastMouseDown: Click?
    /// 拖动过程中相对按下位置的最远距离。
    private var maxDragDistance: CGFloat = 0
    /// 第二次点击被抑制后，匹配的抬起也要吞掉。
    private var suppressNextMouseUp = false

    init(
        doubleClickInterval: TimeInterval,
        doubleClickDistance: CGFloat = 6,
        dragThreshold: CGFloat = 3
    ) {
        self.doubleClickInterval = doubleClickInterval
        self.doubleClickDistance = doubleClickDistance
        self.dragThreshold = dragThreshold
    }

    /// 清除确认期间可能积累的点击、拖动和抑制状态。
    mutating func resetTransientHistory() {
        lastClick = nil
        lastMouseDown = nil
        maxDragDistance = 0
        suppressNextMouseUp = false
    }

    mutating func handle(
        _ event: InputEvent,
        settings: DucpSettings,
        state: inout InteractionState
    ) -> GestureResult {
        switch event.kind {
        case .mouseDown:
            return handlePrimaryMouseDown(
                time: event.timestamp,
                location: event.location,
                modifiers: event.modifiers,
                settings: settings,
                state: &state
            )

        case .mouseDragged:
            return handlePrimaryMouseDragged(location: event.location)

        case .mouseUp:
            return handlePrimaryMouseUp(
                location: event.location,
                clickCount: event.clickCount,
                settings: settings,
                state: &state
            )
        }
    }

    // MARK: - 按下

    private mutating func handlePrimaryMouseDown(
        time: TimeInterval,
        location: CGPoint,
        modifiers: InputModifiers,
        settings: DucpSettings,
        state: inout InteractionState
    ) -> GestureResult {
        let click = Click(time: time, location: location, modifiers: modifiers)

        // 双击判定在第二次按下时进行：合格则立即决定并抑制这一次按下。
        if let previous = lastClick,
           time - previous.time <= doubleClickInterval,
           Self.distance(previous.location, location) <= doubleClickDistance,
           let decision = doubleClickDecision(for: click, settings: settings, state: &state) {
            suppressNextMouseUp = true
            lastClick = nil
            lastMouseDown = nil
            maxDragDistance = 0
            return decision
        }

        // 普通按下：作为潜在双击的“第一次点击”与拖动的起点。
        lastClick = click
        lastMouseDown = click
        maxDragDistance = 0
        return .pass
    }

    /// 按所选触发模式判定第二次按下是否构成粘贴；不合格（未触发模式、状态机返回
    /// `.ignore`）返回 nil，调用方按普通按下处理。
    private func doubleClickDecision(
        for click: Click,
        settings: DucpSettings,
        state: inout InteractionState
    ) -> GestureResult? {
        switch settings.pasteTrigger {
        case .nextDoubleClick:
            let decision = state.decisionForDoubleClick(
                trigger: .nextDoubleClick,
                at: Date(timeIntervalSince1970: click.time)
            )
            guard decision == .paste else { return nil }
            return settings.pasteAction == .confirm ? .suppressAndShowConfirmation : .suppressAndPaste

        case .shiftDoubleClick:
            // 只有按住 Shift 的第二次按下才被拦截；不消耗状态、不触发。
            guard click.modifiers.contains(.shift) else { return nil }
            let decision = state.decisionForDoubleClick(
                trigger: .shiftDoubleClick,
                at: Date(timeIntervalSince1970: click.time)
            )
            guard decision == .paste else { return nil }
            return settings.pasteAction == .confirm ? .suppressAndShowConfirmation : .suppressAndPaste
        }
    }

    // MARK: - 拖动

    private mutating func handlePrimaryMouseDragged(location: CGPoint) -> GestureResult {
        guard let down = lastMouseDown else { return .pass }
        maxDragDistance = max(maxDragDistance, Self.distance(down.location, location))
        return .pass
    }

    // MARK: - 抬起

    private mutating func handlePrimaryMouseUp(
        location: CGPoint,
        clickCount: Int,
        settings: DucpSettings,
        state: inout InteractionState
    ) -> GestureResult {
        // 被抑制的第二次点击：匹配的抬起也吞掉，不再产生任何动作。
        if suppressNextMouseUp {
            suppressNextMouseUp = false
            lastMouseDown = nil
            maxDragDistance = 0
            return .suppressOnly
        }

        // 拖动结束：按下后指针曾越过拖拽阈值才抬起 → 复制候选。
        if let down = lastMouseDown {
            lastMouseDown = nil
            let dragged = maxDragDistance > dragThreshold || Self.distance(down.location, location) > dragThreshold
            maxDragDistance = 0
            if dragged {
                // 拖动结束不构成后续双击的“第一次点击”，清空以免误判。
                lastClick = nil
                // 确认等待期间暂停复制候选：拖动结束原样放行，不交给复制控制器。
                guard !state.suspendsCopyMonitoring else { return .pass }
                return .copyCandidate
            }
        }

        // 触控板“轻点来点按”不会像按压拖拽那样产生可依赖的拖动轨迹；
        // 双击/三击选词或选段由系统 clickState 标记，在抬起后进入同一复制管线。
        guard clickCount >= 2, !state.suspendsCopyMonitoring else { return .pass }
        lastClick = nil
        return .copyCandidate
    }

    private static func distance(_ a: CGPoint, _ b: CGPoint) -> CGFloat {
        CGFloat(hypot(Double(a.x - b.x), Double(a.y - b.y)))
    }
}

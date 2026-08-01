import CoreGraphics
import Foundation

/// 主键鼠标事件携带的修饰键。与 `CGEventFlags` 解耦的纯模型，
/// 核心逻辑只识别 Shift / Control / Option / Command 四个修饰键。
struct InputModifiers: OptionSet, Equatable {
    let rawValue: Int

    static let shift = InputModifiers(rawValue: 1 << 0)
    static let control = InputModifiers(rawValue: 1 << 1)
    static let option = InputModifiers(rawValue: 1 << 2)
    static let command = InputModifiers(rawValue: 1 << 3)

    init(rawValue: Int) { self.rawValue = rawValue }

    /// 从 `CGEventFlags` 映射为纯模型修饰键，供事件适配器使用。
    init(cgEventFlags: CGEventFlags) {
        var result: InputModifiers = []
        if cgEventFlags.contains(.maskShift) { result.insert(.shift) }
        if cgEventFlags.contains(.maskControl) { result.insert(.control) }
        if cgEventFlags.contains(.maskAlternate) { result.insert(.option) }
        if cgEventFlags.contains(.maskCommand) { result.insert(.command) }
        self = result
    }
}

/// 与 `CGEvent` 无关的主键鼠标输入模型。
///
/// `timestamp` 为 `TimeInterval`（epoch 秒），由 `GestureClassifier` 同时用于
/// 双击间隔判定与交互状态过期判定；事件适配器在转换时注入当前时间。
/// `location` 是全局屏幕坐标，用于区分普通点击与拖动（复制候选）。
/// `mouseDragged` 让手势判定跟踪拖动过程中指针曾到达的最远距离：即使拖出阈值后
/// 又回到按下位置附近才抬起，仍按拖动处理。
struct InputEvent: Equatable {
    enum Kind: Equatable {
        case mouseDown
        case mouseDragged
        case mouseUp
    }

    let kind: Kind
    let timestamp: TimeInterval
    let location: CGPoint
    let modifiers: InputModifiers

    static func primaryMouseDown(
        at timestamp: TimeInterval,
        location: CGPoint = .zero,
        modifiers: InputModifiers = []
    ) -> InputEvent {
        InputEvent(kind: .mouseDown, timestamp: timestamp, location: location, modifiers: modifiers)
    }

    static func primaryMouseDragged(
        at timestamp: TimeInterval,
        location: CGPoint,
        modifiers: InputModifiers = []
    ) -> InputEvent {
        InputEvent(kind: .mouseDragged, timestamp: timestamp, location: location, modifiers: modifiers)
    }

    static func primaryMouseUp(
        at timestamp: TimeInterval,
        location: CGPoint = .zero,
        modifiers: InputModifiers = []
    ) -> InputEvent {
        InputEvent(kind: .mouseUp, timestamp: timestamp, location: location, modifiers: modifiers)
    }
}

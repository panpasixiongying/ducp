import CoreGraphics
import Foundation

extension InputModifiers {
    /// 事件监听适配器负责把系统修饰键映射为核心输入模型。
    init(cgEventFlags: CGEventFlags) {
        var result: InputModifiers = []
        if cgEventFlags.contains(.maskShift) { result.insert(.shift) }
        if cgEventFlags.contains(.maskControl) { result.insert(.control) }
        if cgEventFlags.contains(.maskAlternate) { result.insert(.option) }
        if cgEventFlags.contains(.maskCommand) { result.insert(.command) }
        self = result
    }
}

/// 全局输入监听协议。核心逻辑只通过该协议安装/移除鼠标事件监听，
/// 不直接接触 `CGEventTap`。
protocol GlobalInputMonitoring: AnyObject {
    func start(_ handler: @escaping (InputEvent) -> InputDisposition) throws
    func stop()
    /// 监听被系统禁用并已自动重启一次时通知协调器。
    var onTapDisabled: (() -> Void)? { get set }
}

enum InputMonitorError: Error, Equatable {
    case tapCreationFailed
}

/// 用 `CGEventTap` 监听主键鼠标事件的 macOS 适配器。
///
/// - 在 `.cgSessionEventTap` 安装**主动**监听（非 `listenOnly`），把普通鼠标事件转换为
///   `InputEvent`，交给协调器提供的处理器；处理器返回的 `InputDisposition` 决定原样
///   放行（回调返回事件）或吞掉（回调返回 nil）。
/// - 带私有生成标记的事件（应用自己合成的 `Cmd+C` / `Cmd+V`）一律放行，不会再次
///   成为复制候选。
/// - 安全输入开启时一律放行，且不调用处理器（不交给控制器）。
/// - 监听被系统禁用（超时或用户输入）时只尝试重启一次，并通过 `onTapDisabled`
///   通知协调器。
final class CGEventTapInputMonitor: GlobalInputMonitoring {
    private let secureInput: SecureInputClient
    private var handler: ((InputEvent) -> InputDisposition)?
    private var tap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private(set) var restartCount = 0

    var onTapDisabled: (() -> Void)?

    /// 监听被系统禁用后重新启用底层事件源的动作。
    ///
    /// `start()` 会把生产实现设为“重新启用当前 `CFMachPort`”；测试可注入计数替身
    /// 观察“只重启一次”的策略，而不创建真实的全局事件监听。
    var reenableTap: (() -> Void)?

    init(secureInput: SecureInputClient, onTapDisabled: (() -> Void)? = nil) {
        self.secureInput = secureInput
        self.onTapDisabled = onTapDisabled
    }

    deinit {
        if let tap { CGEvent.tapEnable(tap: tap, enable: false) }
        if let source = runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
        }
    }

    // MARK: - GlobalInputMonitoring

    func start(_ handler: @escaping (InputEvent) -> InputDisposition) throws {
        stop()
        self.handler = handler
        restartCount = 0

        guard let newTap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: CGEventTapOptions(rawValue: 0)!, // 主动监听（非 listenOnly）：回调返回 nil 即吞掉事件。
            eventsOfInterest: Self.eventMask,
            callback: Self.tapCallback,
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else {
            self.handler = nil
            throw InputMonitorError.tapCreationFailed
        }

        tap = newTap
        reenableTap = { [weak self] in
            guard let self, let tap = self.tap else { return }
            CGEvent.tapEnable(tap: tap, enable: true)
        }
        if let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, newTap, 0) {
            runLoopSource = source
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        }
        CGEvent.tapEnable(tap: newTap, enable: true)
    }

    func stop() {
        if let tap { CGEvent.tapEnable(tap: tap, enable: false) }
        if let source = runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
        }
        tap = nil
        runLoopSource = nil
        handler = nil
        reenableTap = nil
        restartCount = 0
    }

    /// 只关心主键按下/拖动/抬起。Tap 禁用事件由系统直接送达回调，无需加入掩码。
    static var eventMask: CGEventMask {
        CGEventMask(1 << CGEventType.leftMouseDown.rawValue)
            | CGEventMask(1 << CGEventType.leftMouseDragged.rawValue)
            | CGEventMask(1 << CGEventType.leftMouseUp.rawValue)
    }

    // MARK: - 事件转换与分派

    /// 把 `CGEvent` 转换为纯 `InputEvent`；非主键鼠标事件返回 nil。
    static func convert(_ event: CGEvent, type: CGEventType) -> InputEvent? {
        let location = event.location
        let modifiers = InputModifiers(cgEventFlags: event.flags)
        let clickCount = Int(event.getIntegerValueField(.mouseEventClickState))
        switch type {
        case .leftMouseDown:
            return .primaryMouseDown(
                at: Date().timeIntervalSince1970,
                location: location,
                modifiers: modifiers,
                clickCount: clickCount
            )
        case .leftMouseDragged:
            return .primaryMouseDragged(
                at: Date().timeIntervalSince1970,
                location: location,
                modifiers: modifiers,
                clickCount: clickCount
            )
        case .leftMouseUp:
            return .primaryMouseUp(
                at: Date().timeIntervalSince1970,
                location: location,
                modifiers: modifiers,
                clickCount: clickCount
            )
        default:
            return nil
        }
    }

    /// 分派决策：返回 `true` 表示原样放行，`false` 表示吞掉事件。
    /// 抽为可测的内部方法；C 回调只负责 `Unmanaged` 包装。测试可显式传入处理器。
    func shouldPass(
        cgEvent: CGEvent,
        type: CGEventType,
        handler: ((InputEvent) -> InputDisposition)? = nil
    ) -> Bool {
        // 监听被系统禁用：只重启一次并通知协调器，事件本身放行。
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            handleTapDisabled(type: type)
            return true
        }

        // 应用合成的 Cmd+C / Cmd+V 带私有标记：一律放行，不成为复制候选。
        if cgEvent.getIntegerValueField(.eventSourceUserData) == CGKeyboardEventPoster.generatedEventTag {
            return true
        }

        // 只转换主键鼠标事件；其它事件原样放行。
        guard type == .leftMouseDown || type == .leftMouseDragged || type == .leftMouseUp else { return true }

        // 安全输入：一律放行，绝不交给控制器。
        if secureInput.isSecureInputActive {
            return true
        }

        guard let inputEvent = Self.convert(cgEvent, type: type) else { return true }
        guard let resolvedHandler = handler ?? self.handler else { return true }
        return resolvedHandler(inputEvent) == .pass
    }

    private func handleTapDisabled(type: CGEventType) {
        guard restartCount == 0 else { return }
        restartCount += 1
        reenableTap?()
        onTapDisabled?()
    }

    private func handleTap(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        shouldPass(cgEvent: event, type: type) ? Unmanaged.passUnretained(event) : nil
    }

    private static let tapCallback: CGEventTapCallBack = { _, type, event, userInfo in
        guard let userInfo else { return Unmanaged.passUnretained(event) }
        let monitor = Unmanaged<CGEventTapInputMonitor>.fromOpaque(userInfo).takeUnretainedValue()
        return monitor.handleTap(type: type, event: event)
    }
}

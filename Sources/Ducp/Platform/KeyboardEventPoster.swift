import CoreGraphics
import Foundation

/// 发送带标记 `Cmd+C`、`Cmd+V` 键盘事件的协议。核心逻辑只通过该协议请求
/// 复制/粘贴，不直接构造 `CGEvent`。
protocol KeyboardEventPosting {
    func postCopy() throws
    func postPaste() throws
}

enum KeyboardEventPostingError: Error, Equatable {
    case eventCreationFailed
}

/// 用合成 `CGEvent` 实现复制/粘贴：向当前焦点应用发送标准 `Cmd+C` / `Cmd+V`，
/// 由目标应用自行处理。所有按下与抬起事件都带同一个固定私有 `Int64` 标记，
/// 供事件监听器识别并忽略应用自身生成的复制/粘贴事件。
final class CGKeyboardEventPoster: KeyboardEventPosting {
    /// 固定私有标记：`ducp` 的 ASCII 码（0x64 0x75 0x63 0x70）。
    /// 所有合成的 Cmd+C / Cmd+V 按下与抬起事件都写入该值。
    static let generatedEventTag: Int64 = 0x64756370

    private static let copyKeyCode: CGKeyCode = 8   // kVK_ANSI_C
    private static let pasteKeyCode: CGKeyCode = 9  // kVK_ANSI_V

    func postCopy() throws {
        try post(keyCode: Self.copyKeyCode)
    }

    func postPaste() throws {
        try post(keyCode: Self.pasteKeyCode)
    }

    private func post(keyCode: CGKeyCode) throws {
        guard let source = CGEventSource(stateID: .hidSystemState) else {
            throw KeyboardEventPostingError.eventCreationFailed
        }
        try postKey(keyCode, keyDown: true, source: source)
        try postKey(keyCode, keyDown: false, source: source)
    }

    private func postKey(_ keyCode: CGKeyCode, keyDown: Bool, source: CGEventSource) throws {
        guard let event = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: keyDown) else {
            throw KeyboardEventPostingError.eventCreationFailed
        }
        Self.markGenerated(event)
        event.post(tap: .cghidEventTap)
    }

    /// 给事件打上生成标记：Cmd 修饰键 + 私有 `generatedEventTag`。提取为不发送事件的
    /// 纯函数，便于测试验证每次合成事件都带标记（实际发送仍需辅助功能权限）。
    @discardableResult
    static func markGenerated(_ event: CGEvent) -> CGEvent {
        event.flags = .maskCommand
        event.setIntegerValueField(.eventSourceUserData, value: generatedEventTag)
        return event
    }
}

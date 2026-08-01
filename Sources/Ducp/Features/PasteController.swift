import Foundation

/// 立即或确认粘贴的请求编排。
///
/// 立即模式在 `requestPaste(action: .immediate)` 时发送一次带标记 `Cmd+V`；确认模式
/// 只返回 `.needsConfirmation` 而不发送任何事件，等待用户通过 `confirmPaste()` 明确
/// 确认后才发送一次。`cancelPaste()` 或直接关闭确认控件不会生成任何键盘事件，也
/// 不改变剪贴板。
final class PasteController: Pasting {
    private let poster: KeyboardEventPosting

    init(poster: KeyboardEventPosting) {
        self.poster = poster
    }

    func requestPaste(action: PasteAction) throws -> PasteResult {
        switch action {
        case .immediate:
            try poster.postPaste()
            return .posted
        case .confirm:
            return .needsConfirmation
        }
    }

    func confirmPaste() throws -> PasteResult {
        try poster.postPaste()
        return .posted
    }

    func cancelPaste() {}
}

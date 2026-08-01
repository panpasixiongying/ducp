import Foundation

/// 立即或确认粘贴的请求编排。
///
/// 立即模式在 `requestPaste(action: .immediate)` 时发送一次带标记 `Cmd+V`；确认模式
/// 只返回 `.needsConfirmation` 而不发送任何事件，等待用户通过 `confirmPaste()` 明确
/// 确认后才发送一次。`cancelPaste()` 或直接关闭确认控件不会生成任何键盘事件，也
/// 不改变剪贴板。
final class PasteController: Pasting {
    private let poster: KeyboardEventPosting
    private let eligibility: ActionEligibilityChecking

    init(poster: KeyboardEventPosting, eligibility: ActionEligibilityChecking) {
        self.poster = poster
        self.eligibility = eligibility
    }

    func requestPaste(action: PasteAction) throws -> PasteResult {
        switch action {
        case .immediate:
            // 最终资格复核：发送合成 Cmd+V 前一刻再次确认权限与安全状态。
            guard eligibility.isEligible else { return .unavailable }
            try poster.postPaste()
            return .posted
        case .confirm:
            return .needsConfirmation
        }
    }

    func confirmPaste() throws -> PasteResult {
        // 最终资格复核：确认等待期间状态变化时不再发送合成 Cmd+V。
        guard eligibility.isEligible else { return .unavailable }
        try poster.postPaste()
        return .posted
    }

    func cancelPaste() {}
}

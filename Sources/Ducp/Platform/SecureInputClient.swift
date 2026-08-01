import ApplicationServices
import Carbon.HIToolbox
import Foundation

/// 安全输入检测协议。安全状态下事件必须放行，且不得交给控制器；
/// 协调器在触发复制候选前还要检查焦点元素是否为安全文本框。
protocol SecureInputClient: AnyObject {
    /// macOS 全局“安全输入”是否开启（`IsSecureEventInputEnabled()`）。
    var isSecureInputActive: Bool { get }
    /// 可访问性焦点元素是否为安全文本框。
    func isSecureTextElementFocused() -> Bool
}

/// macOS 安全输入客户端。
///
/// - 全局安全输入使用 `IsSecureEventInputEnabled()`。
/// - 焦点元素检查读取系统级可访问性焦点元素的子角色；无权读取或子角色不是
///   `AXSecureTextField`（`kAXSecureTextFieldSubrole`）时返回 false。
final class MacSecureInputClient: SecureInputClient {
    var isSecureInputActive: Bool {
        IsSecureEventInputEnabled()
    }

    func isSecureTextElementFocused() -> Bool {
        guard Self.isProcessTrusted else { return false }

        let systemWide = AXUIElementCreateSystemWide()
        var focusedValue: CFTypeRef?
        let focusedError = AXUIElementCopyAttributeValue(
            systemWide,
            kAXFocusedUIElementAttribute as CFString,
            &focusedValue
        )
        guard focusedError == .success, let focusedElement = focusedValue else { return false }

        var subroleValue: CFTypeRef?
        let subroleError = AXUIElementCopyAttributeValue(
            focusedElement as! AXUIElement,
            kAXSubroleAttribute as CFString,
            &subroleValue
        )
        guard subroleError == .success, let subrole = subroleValue else { return false }

        return Self.isSecureTextSubrole(subrole as? String)
    }

    /// 可访问性信任检查。无权读取焦点元素时直接判定为“非安全文本”。
    static var isProcessTrusted: Bool {
        AXIsProcessTrusted()
    }

    /// 子角色分类的纯函数：只有 `AXSecureTextField` 子角色才视为安全文本框。
    static func isSecureTextSubrole(_ subrole: String?) -> Bool {
        subrole == kAXSecureTextFieldSubrole as String
    }
}

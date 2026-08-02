import ApplicationServices
import Carbon.HIToolbox
import Foundation

enum SecureTextFocusState: Equatable {
    case secure
    case notSecure
    case unknown
}

/// 安全输入检测协议。安全状态下事件必须放行，且不得交给控制器；
/// 协调器在触发复制候选前还要检查焦点元素是否为安全文本框。
protocol SecureInputClient: AnyObject {
    /// macOS 全局“安全输入”是否开启（`IsSecureEventInputEnabled()`）。
    var isSecureInputActive: Bool { get }
    /// 可访问性焦点元素的安全状态；无法可靠读取时返回 `.unknown`。调用方只拦截
    /// 明确的 `.secure`，全局安全输入检查负责无法读取焦点的场景。
    var secureTextFocusState: SecureTextFocusState { get }
}

/// macOS 安全输入客户端。
///
/// - 全局安全输入使用 `IsSecureEventInputEnabled()`。
/// - 焦点元素检查读取系统级可访问性焦点元素的子角色；无权读取或子角色不是
///   `AXSecureTextField`（`kAXSecureTextFieldSubrole`）时返回 `.notSecure`；无法可靠读取
///   时返回 `.unknown`；调用方仅在明确识别为安全文本框时停止当前复制/粘贴。
final class MacSecureInputClient: SecureInputClient {
    var isSecureInputActive: Bool {
        IsSecureEventInputEnabled()
    }

    var secureTextFocusState: SecureTextFocusState {
        guard Self.isProcessTrusted else { return .unknown }

        let systemWide = AXUIElementCreateSystemWide()
        var focusedValue: CFTypeRef?
        let focusedError = AXUIElementCopyAttributeValue(
            systemWide,
            kAXFocusedUIElementAttribute as CFString,
            &focusedValue
        )
        guard focusedError == .success, let focusedValue else { return .unknown }
        guard CFGetTypeID(focusedValue) == AXUIElementGetTypeID() else { return .unknown }
        let focusedElement = focusedValue as! AXUIElement

        var subroleValue: CFTypeRef?
        let subroleError = AXUIElementCopyAttributeValue(
            focusedElement,
            kAXSubroleAttribute as CFString,
            &subroleValue
        )
        guard subroleError == .success, let subroleValue else { return .unknown }

        return Self.classifySecureFocus(isProcessTrusted: true, focusedSubrole: subroleValue as? String)
    }

    /// 可访问性信任检查。无权读取焦点元素时返回 `.unknown`。
    static var isProcessTrusted: Bool {
        AXIsProcessTrusted()
    }

    static func classifySecureFocus(
        isProcessTrusted: Bool,
        focusedSubrole: String?
    ) -> SecureTextFocusState {
        guard isProcessTrusted, let focusedSubrole else { return .unknown }
        return focusedSubrole == kAXSecureTextFieldSubrole as String ? .secure : .notSecure
    }

    /// 子角色分类的纯函数：只有 `AXSecureTextField` 子角色才视为安全文本框。
    static func isSecureTextSubrole(_ subrole: String?) -> Bool {
        subrole == kAXSecureTextFieldSubrole as String
    }
}

import CoreGraphics
import Foundation

/// 会话安全检测协议。登录窗口 / 锁屏等不安全会话下，监听、复制与粘贴都必须
/// fail-closed：停止监听、放行事件、绝不生成复制/粘贴键盘事件。
protocol SessionSecurityClient: AnyObject {
    /// 当前会话是否处于不安全状态（登录窗口、锁屏）。
    var isUnsafeSession: Bool { get }
}

/// macOS 会话安全客户端。
///
/// 通过 `CGSessionCopyCurrentDictionary()` 读取当前会话状态：取不到会话字典
/// （登录窗口）、屏幕已锁定（`CGSSessionScreenIsLocked`）或不在控制台会话时按
/// 不安全处理（fail-closed）。只依赖 C 层 API，可在任意执行上下文调用。
final class MacSessionSecurityClient: SessionSecurityClient {
    var isUnsafeSession: Bool {
        guard let dict = CGSessionCopyCurrentDictionary() as? [String: Any] else {
            // 无会话字典（如登录窗口）→ 视为不安全。
            return true
        }
        // 锁屏：屏幕锁定私有键为真。
        if (dict["CGSSessionScreenIsLocked"] as? Bool) == true {
            return true
        }
        // 不在控制台会话（注销中 / 切换用户）→ 视为不安全。
        return (dict[kCGSessionOnConsoleKey as String] as? Bool) != true
    }
}

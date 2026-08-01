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
/// 通过 `CGSessionCopyCurrentDictionary()` 读取当前会话状态。会话只在“明确识别为
/// 已登录 + 控制台 + 未锁定”时才安全；任何缺失 / 非布尔 / 未知取值都判为不安全
/// （fail-closed）。
///
/// `CGSSessionScreenIsLocked` 是私有会话字典细节，macOS 仅在屏幕锁定时写入该键：
/// 键缺失即“未锁定”；键存在时必须为布尔，为真即锁定，非布尔（未知取值）判为
/// 不安全。`kCGSessionLoginDoneKey` 为公开键，登录未完成（登录窗口）时不为真，
/// 此时一律判为不安全。
final class MacSessionSecurityClient: SessionSecurityClient {
    var isUnsafeSession: Bool {
        Self.isUnsafeSession(CGSessionCopyCurrentDictionary() as? [String: Any])
    }

    /// 纯分类：给定会话字典判定是否安全。供测试直接喂入合成字典验证 fail-closed。
    static func isUnsafeSession(_ dict: [String: Any]?) -> Bool {
        guard let dict else {
            // 无会话字典（登录窗口 / 无 GUI 会话）→ 不安全。
            return true
        }
        // 必须在控制台会话（注销中 / 切换用户时不在控制台）。
        guard let onConsole = dict[kCGSessionOnConsoleKey as String] as? Bool, onConsole else {
            return true
        }
        // 必须已完成登录（登录窗口 loginDone 为 false / 缺失）。
        guard let loginDone = dict[kCGSessionLoginDoneKey as String] as? Bool, loginDone else {
            return true
        }
        // 锁屏键：缺失 = 未锁定（macOS 仅锁定时写入）；存在时必须为布尔，
        // 为真即锁定；非布尔（未知取值）→ 不安全。
        if let lockedValue = dict["CGSSessionScreenIsLocked"] {
            guard let locked = lockedValue as? Bool else { return true }
            return locked
        }
        return false
    }
}

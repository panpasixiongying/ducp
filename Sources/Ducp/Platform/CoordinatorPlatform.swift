import AppKit
import Foundation

/// 平台验证的前台应用状态。原始 bundle identifier 不进入核心会话分类逻辑。
enum ForegroundApplicationState: Equatable, Sendable {
    case verifiedUserApplication
    case loginWindow
    case unavailable
}

/// 协调器依赖的实时平台值。核心协调器不直接读取 `NSEvent` / `Thread` /
/// `NSWorkspace`，通过该注入边界读取；测试注入替身获得确定值。
protocol CoordinatorPlatform: AnyObject {
    /// 用户系统设置中的双击间隔（实时读取）。
    var doubleClickInterval: TimeInterval { get }
    /// 当前执行上下文是否为主线程（同步 tap 判定需要）。
    var isMainThread: Bool { get }
    /// 平台验证的当前前台应用状态。会话安全检测用它佐证“锁状态未知”时屏幕仍处于
    /// 可用的已登录会话；原始 bundle identifier 不跨过平台边界。
    var foregroundApplicationState: ForegroundApplicationState { get }
}

/// AppKit 平台实现：实时返回 `NSEvent.doubleClickInterval`、`Thread.isMainThread` 与
/// 经验证的 `NSWorkspace.shared.frontmostApplication?.bundleIdentifier` 状态。
final class AppKitCoordinatorPlatform: CoordinatorPlatform {
    var doubleClickInterval: TimeInterval { NSEvent.doubleClickInterval }
    var isMainThread: Bool { Thread.isMainThread }
    var foregroundApplicationState: ForegroundApplicationState {
        guard let bundleIdentifier = NSWorkspace.shared.frontmostApplication?.bundleIdentifier else {
            return .unavailable
        }
        if bundleIdentifier == "com.apple.loginwindow" {
            return .loginWindow
        }
        guard !bundleIdentifier.isEmpty else { return .unavailable }
        return .verifiedUserApplication
    }
}

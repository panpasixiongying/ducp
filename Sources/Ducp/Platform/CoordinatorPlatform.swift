import AppKit
import Foundation

/// 协调器依赖的实时平台值。核心协调器不直接读取 `NSEvent` / `Thread` /
/// `NSWorkspace`，通过该注入边界读取；测试注入替身获得确定值。
protocol CoordinatorPlatform: AnyObject {
    /// 用户系统设置中的双击间隔（实时读取）。
    var doubleClickInterval: TimeInterval { get }
    /// 当前执行上下文是否为主线程（同步 tap 判定需要）。
    var isMainThread: Bool { get }
    /// 当前最前台应用的 bundle identifier。登录窗口 / 无前台应用时为 nil。
    /// 会话安全检测用它佐证“锁状态未知”时屏幕仍处于可用的已登录会话。
    var foregroundBundleIdentifier: String? { get }
}

/// AppKit 平台实现：实时返回 `NSEvent.doubleClickInterval`、`Thread.isMainThread`
/// 与 `NSWorkspace.shared.frontmostApplication?.bundleIdentifier`。
final class AppKitCoordinatorPlatform: CoordinatorPlatform {
    var doubleClickInterval: TimeInterval { NSEvent.doubleClickInterval }
    var isMainThread: Bool { Thread.isMainThread }
    var foregroundBundleIdentifier: String? {
        NSWorkspace.shared.frontmostApplication?.bundleIdentifier
    }
}

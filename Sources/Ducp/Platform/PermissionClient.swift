import AppKit
import ApplicationServices
import CoreGraphics

/// 权限查询与系统设置跳转协议。核心逻辑只依赖该协议判断权限，不直接调用
/// AX/CG 系统 API。两项权限未全部授予前，调用方不得安装事件监听或生成键盘事件。
protocol PermissionClient {
    var accessibilityGranted: Bool { get }
    var inputMonitoringGranted: Bool { get }
    func openPrivacySettings()
}

/// macOS 权限客户端。
///
/// - 辅助功能：使用 `AXIsProcessTrusted()` 信任检查。
/// - 输入监控：使用最小事件监听探测（尝试创建只读 `CGEventTap`），不伪造“已授权”。
/// - 系统设置：跳转到当前缺失权限对应的隐私面板。
final class MacPermissionClient: PermissionClient {
    var accessibilityGranted: Bool {
        AXIsProcessTrusted()
    }

    var inputMonitoringGranted: Bool {
        Self.canCreateInputProbeTap
    }

    func openPrivacySettings() {
        NSWorkspace.shared.open(Self.privacySettingsURL(accessibilityGranted: accessibilityGranted))
    }

    /// 缺失权限对应隐私面板的 URL。纯函数，便于测试。先补最可能缺失的辅助功能面板；
    /// 都已授予时打开输入监控面板。
    static func privacySettingsURL(accessibilityGranted: Bool) -> URL {
        let pane = accessibilityGranted ? "ListenEvent" : "Accessibility"
        return URL(
            string: "x-apple.systempreferences:com.apple.preference.security?Privacy_\(pane)"
        )!
    }

    /// 输入监控探测关心的事件掩码：仅 keyDown。纯常量，便于测试。
    static var inputProbeEventMask: CGEventMask {
        CGEventMask(1 << CGEventType.keyDown.rawValue)
    }

    /// 最小事件监听探测：尝试为会话事件源创建只读键盘事件 Tap。无输入监控权限时
    /// `CGEvent.tapCreate` 返回 nil。探测只在被调用时发生，不持久安装监听，也
    /// 不要求 Tap 进入 RunLoop。
    private static var canCreateInputProbeTap: Bool {
        let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .listenOnly,
            eventsOfInterest: inputProbeEventMask,
            callback: Self.inputProbeCallback,
            userInfo: nil
        )
        return tap != nil
    }

    private static let inputProbeCallback: CGEventTapCallBack = { _, _, _, _ in nil }
}

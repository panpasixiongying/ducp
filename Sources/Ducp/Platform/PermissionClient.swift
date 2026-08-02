import AppKit
@preconcurrency import ApplicationServices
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
/// - 输入监控：使用系统的 `CGPreflightListenEventAccess()` 权限预检。
/// - 系统设置：跳转到当前缺失权限对应的隐私面板。
final class MacPermissionClient: PermissionClient {
    private let accessibilityCheck: () -> Bool
    private let inputMonitoringCheck: () -> Bool
    private let requestAccessibilityAccess: () -> Void
    private let requestInputMonitoringAccess: () -> Void
    private let openSettings: (URL) -> Void

    init(
        accessibilityCheck: @escaping () -> Bool = { AXIsProcessTrusted() },
        inputMonitoringCheck: @escaping () -> Bool = { CGPreflightListenEventAccess() },
        requestAccessibilityAccess: @escaping () -> Void = {
            let promptKey = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
            let options = [promptKey: true] as CFDictionary
            _ = AXIsProcessTrustedWithOptions(options)
        },
        requestInputMonitoringAccess: @escaping () -> Void = {
            _ = CGRequestListenEventAccess()
        },
        openSettings: @escaping (URL) -> Void = { NSWorkspace.shared.open($0) }
    ) {
        self.accessibilityCheck = accessibilityCheck
        self.inputMonitoringCheck = inputMonitoringCheck
        self.requestAccessibilityAccess = requestAccessibilityAccess
        self.requestInputMonitoringAccess = requestInputMonitoringAccess
        self.openSettings = openSettings
    }

    var accessibilityGranted: Bool {
        accessibilityCheck()
    }

    var inputMonitoringGranted: Bool {
        inputMonitoringCheck()
    }

    func openPrivacySettings() {
        let hasAccessibilityAccess = accessibilityGranted
        let hasInputMonitoringAccess = inputMonitoringGranted
        if !hasAccessibilityAccess {
            requestAccessibilityAccess()
        }
        if !hasInputMonitoringAccess {
            requestInputMonitoringAccess()
        }
        openSettings(Self.privacySettingsURL(accessibilityGranted: hasAccessibilityAccess))
    }

    /// 缺失权限对应隐私面板的 URL。纯函数，便于测试。先补最可能缺失的辅助功能面板；
    /// 都已授予时打开输入监控面板。
    static func privacySettingsURL(accessibilityGranted: Bool) -> URL {
        let pane = accessibilityGranted ? "ListenEvent" : "Accessibility"
        return URL(
            string: "x-apple.systempreferences:com.apple.preference.security?Privacy_\(pane)"
        )!
    }

}

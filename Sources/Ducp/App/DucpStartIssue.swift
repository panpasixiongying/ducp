import Foundation

/// 两项 macOS 隐私权限的即时状态，供菜单栏显示具体缺失项。
struct DucpPermissionStatus: Equatable {
    let accessibilityGranted: Bool
    let inputMonitoringGranted: Bool

    var isGranted: Bool {
        accessibilityGranted && inputMonitoringGranted
    }

    var accessibilityMessage: String {
        "辅助功能：\(accessibilityGranted ? "已授权" : "未授权")"
    }

    var inputMonitoringMessage: String {
        "输入监控：\(inputMonitoringGranted ? "已授权" : "未授权")"
    }
}

/// 启动全局监听失败时展示给用户的可操作原因。
enum DucpStartIssue: Equatable {
    case missingPermission
    case unsafeSession
    case eventTapCreationFailed
    case unknown

    init(error: Error) {
        if let permissionError = error as? DucpPermissionError {
            switch permissionError {
            case .missingPermission:
                self = .missingPermission
            case .unsafeSession:
                self = .unsafeSession
            }
            return
        }
        if error is InputMonitorError {
            self = .eventTapCreationFailed
            return
        }
        self = .unknown
    }

    var message: String {
        switch self {
        case .missingPermission:
            return "请在系统设置中给 ducp 授予“辅助功能”和“输入监控”权限。"
        case .unsafeSession:
            return "当前处于登录窗口或锁屏会话，ducp 暂时保持关闭。"
        case .eventTapCreationFailed:
            return "macOS 未能创建全局输入监听，请确认已从 Ducp.app 启动并完成授权。"
        case .unknown:
            return "ducp 无法启动输入监听，请重新启动应用。"
        }
    }
}

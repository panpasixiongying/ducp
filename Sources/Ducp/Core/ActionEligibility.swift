import Foundation

/// 生成复制/粘贴键盘事件前的最终资格检查。
///
/// 协调器与复制/粘贴控制器共用同一个注入实例：控制器在发送合成 `Cmd+C` / `Cmd+V`
/// 的前一刻调用，协调器在把动作交给控制器前也复核一次，确保权限或安全状态在
/// 判定与执行之间的异步 / 系统事件边界上发生变化时不会产生越权复制/粘贴。
protocol ActionEligibilityChecking {
    /// 当前是否允许生成复制/粘贴键盘事件。
    var isEligible: Bool { get }
}

/// 生产资格检查器：辅助功能 + 输入监控权限全部授予、无全局安全输入、焦点元素
/// 不是安全文本框、会话不在登录/锁屏状态，才算可执行。
final class ActionEligibilityChecker: ActionEligibilityChecking {
    private let permissions: PermissionClient
    private let secureInput: SecureInputClient
    private let sessionSecurity: SessionSecurityClient

    init(
        permissions: PermissionClient,
        secureInput: SecureInputClient,
        sessionSecurity: SessionSecurityClient
    ) {
        self.permissions = permissions
        self.secureInput = secureInput
        self.sessionSecurity = sessionSecurity
    }

    var isEligible: Bool {
        permissions.accessibilityGranted
            && permissions.inputMonitoringGranted
            && !secureInput.isSecureInputActive
            && !secureInput.isSecureTextElementFocused()
            && !sessionSecurity.isUnsafeSession
    }
}

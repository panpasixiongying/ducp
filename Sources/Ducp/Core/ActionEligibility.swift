import Foundation

/// 生成复制/粘贴键盘事件前的最终资格检查。
///
/// 协调器与复制/粘贴控制器共用同一个注入实例：控制器在发送合成 `Cmd+C` / `Cmd+V`
/// 的前一刻调用，协调器在把动作交给控制器前也复核一次，确保权限或安全状态在
/// 判定与执行之间的异步 / 系统事件边界上发生变化时不会产生越权复制/粘贴。
protocol ActionEligibilityChecking {
    /// 当前是否允许生成复制/粘贴键盘事件。
    var isEligible: Bool { get }
    /// 当前是否允许生成复制/粘贴键盘事件；传入世代时还必须匹配当前运行时许可。
    func isEligible(for expectedGeneration: Int?) -> Bool
}

extension ActionEligibilityChecking {
    /// 旧的测试替身与非世代调用保持既有行为；生产检查器覆盖该方法以验证世代。
    func isEligible(for expectedGeneration: Int?) -> Bool {
        isEligible
    }
}

/// 运行时动作许可：协调器控制的“监听活动”状态。
///
/// 监听成功启动后才打开，停止 / 复位前先关闭。复制/粘贴控制器通过共享的资格检查器
/// 在发送合成键盘事件前复核该许可，确保停止期间排队或在途的复制/粘贴操作不会继续
/// 生成 `Cmd+C` / `Cmd+V`。协调器在主执行器写入，而复制控制器的非隔离异步任务在
/// 后台线程读取，因此读写都用锁保护（跨线程安全）。
final class RuntimeActionPermit: @unchecked Sendable {
    private let lock = NSLock()
    private var activeGeneration: Int?

    /// 仅为指定监听世代打开许可。
    func open(for generation: Int) {
        lock.lock()
        defer { lock.unlock() }
        activeGeneration = generation
    }

    /// 关闭许可。停止/复位前调用，令旧世代与任何活动世代都失效。
    func close() {
        lock.lock()
        defer { lock.unlock() }
        activeGeneration = nil
    }

    /// 在同一把锁下验证许可是否活动且（如提供）属于期望世代。
    func isOpen(for expectedGeneration: Int?) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard let activeGeneration else { return false }
        return expectedGeneration.map { $0 == activeGeneration } ?? true
    }
}

/// 生产资格检查器：运行时许可打开（协调器正在监听）且辅助功能 + 输入监控权限全部
/// 授予、无全局安全输入、焦点元素不是安全文本框、会话不在登录/锁屏状态，才算可执行。
final class ActionEligibilityChecker: ActionEligibilityChecking {
    private let permissions: PermissionClient
    private let secureInput: SecureInputClient
    private let sessionSecurity: SessionSecurityClient
    private let permit: RuntimeActionPermit

    init(
        permissions: PermissionClient,
        secureInput: SecureInputClient,
        sessionSecurity: SessionSecurityClient,
        permit: RuntimeActionPermit = RuntimeActionPermit()
    ) {
        self.permissions = permissions
        self.secureInput = secureInput
        self.sessionSecurity = sessionSecurity
        self.permit = permit
    }

    var isEligible: Bool {
        isEligible(for: nil)
    }

    func isEligible(for expectedGeneration: Int?) -> Bool {
        return permit.isOpen(for: expectedGeneration)
            && permissions.accessibilityGranted
            && permissions.inputMonitoringGranted
            && !secureInput.isSecureInputActive
            && !secureInput.isSecureTextElementFocused()
            && !sessionSecurity.isUnsafeSession
    }
}

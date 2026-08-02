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
    /// 在最终资格与生成世代边界内执行一次键盘动作。生产实现会把资格检查与动作
    /// 放在同一运行时许可锁内，避免停止 / 重新启用插入动作间隙。
    func executeIfEligible<T>(
        for expectedGeneration: Int?,
        action: () throws -> T
    ) rethrows -> T?
}

extension ActionEligibilityChecking {
    /// 旧的测试替身与非世代调用保持既有行为；生产检查器覆盖该方法以验证世代。
    func isEligible(for expectedGeneration: Int?) -> Bool {
        isEligible
    }

    func executeIfEligible<T>(
        for expectedGeneration: Int?,
        action: () throws -> T
    ) rethrows -> T? {
        guard isEligible(for: expectedGeneration) else { return nil }
        return try action()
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

    /// 在验证世代、动态资格并执行键盘动作期间保持许可锁，令生命周期变更只能在线性化
    /// 到动作之前或动作完成之后。
    func executeIfOpen<T>(
        for expectedGeneration: Int?,
        isEligible: () -> Bool,
        action: () throws -> T
    ) rethrows -> T? {
        lock.lock()
        defer { lock.unlock() }
        guard let activeGeneration,
              expectedGeneration.map({ $0 == activeGeneration }) ?? true,
              isEligible() else {
            return nil
        }
        return try action()
    }
}

/// 生产资格检查器：运行时许可打开（协调器正在监听）且辅助功能 + 输入监控权限全部
/// 授予、无全局安全输入、焦点元素不是明确的安全文本框、会话不在登录/锁屏状态，才算可执行。
/// AX 无法读取焦点时依赖全局安全输入检查，不阻断普通应用的复制/粘贴。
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
            && externalConditionsAreEligible
    }

    func executeIfEligible<T>(
        for expectedGeneration: Int?,
        action: () throws -> T
    ) rethrows -> T? {
        try permit.executeIfOpen(
            for: expectedGeneration,
            isEligible: { self.externalConditionsAreEligible },
            action: action
        )
    }

    private var externalConditionsAreEligible: Bool {
        guard permissions.accessibilityGranted,
              permissions.inputMonitoringGranted,
              !secureInput.isSecureInputActive else {
            return false
        }
        guard secureInput.secureTextFocusState != .secure else { return false }
        return !sessionSecurity.isUnsafeSession
    }
}

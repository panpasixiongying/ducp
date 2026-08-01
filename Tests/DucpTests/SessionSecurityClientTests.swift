import CoreGraphics
import Foundation
import XCTest
@testable import Ducp

/// Task 7 fix round 2：会话安全纯分类测试。
///
/// 直接向 `MacSessionSecurityClient.isUnsafeSession(_:)` 喂入合成会话字典，
/// 验证 fail-closed 判定：只有明确识别为“已登录 + 控制台 + 未锁定”的会话才算安全，
/// 任何缺失 / 非布尔 / 未知取值都判为不安全。锁屏私有键缺失是 macOS 的“未锁定”
/// 信号（系统仅在锁定时写入该键），因此该键缺失本身不是不安全状态。
final class SessionSecurityClientTests: XCTestCase {

    /// 构造合成会话字典。`screenLocked` 传 nil 表示“CGSSessionScreenIsLocked”键缺失。
    private func session(
        onConsole: Any? = true,
        loginDone: Any? = true,
        screenLocked: Any? = nil
    ) -> [String: Any] {
        var dict: [String: Any] = [:]
        if let onConsole {
            dict[kCGSessionOnConsoleKey as String] = onConsole
        }
        if let loginDone {
            dict[kCGSessionLoginDoneKey as String] = loginDone
        }
        if let screenLocked {
            dict["CGSSessionScreenIsLocked"] = screenLocked
        }
        return dict
    }

    // MARK: - 正常安全会话

    func testNormalLoggedInOnConsoleUnlockedSessionIsSafe() {
        // 已登录控制台会话且锁屏键缺失（macOS 未锁定时的常态）。
        XCTAssertFalse(MacSessionSecurityClient.isUnsafeSession(
            session(onConsole: true, loginDone: true)
        ))
    }

    func testPresentFalseLockedKeyIsSafe() {
        // 锁屏键显式为 false 同样视为未锁定。
        XCTAssertFalse(MacSessionSecurityClient.isUnsafeSession(
            session(onConsole: true, loginDone: true, screenLocked: false)
        ))
    }

    // MARK: - 不安全会话

    func testLoginNotCompletedIsUnsafe() {
        // 登录尚未完成（登录窗口）：显式 false 与键缺失都是不安全。
        XCTAssertTrue(MacSessionSecurityClient.isUnsafeSession(
            session(onConsole: true, loginDone: false)
        ))
        XCTAssertTrue(MacSessionSecurityClient.isUnsafeSession(
            session(onConsole: true, loginDone: nil)
        ))
    }

    func testOffConsoleSessionIsUnsafe() {
        // 不在控制台会话（注销中 / 切换用户 / 无 GUI 会话）。
        XCTAssertTrue(MacSessionSecurityClient.isUnsafeSession(
            session(onConsole: false, loginDone: true)
        ))
        XCTAssertTrue(MacSessionSecurityClient.isUnsafeSession(
            session(onConsole: nil, loginDone: true)
        ))
    }

    func testLockedScreenIsUnsafe() {
        XCTAssertTrue(MacSessionSecurityClient.isUnsafeSession(
            session(onConsole: true, loginDone: true, screenLocked: true)
        ))
    }

    func testMissingOrMalformedValuesAreUnsafe() {
        // 无会话字典（登录窗口 / 无 GUI 会话）。
        XCTAssertTrue(MacSessionSecurityClient.isUnsafeSession(nil))
        // 关键值缺失或非布尔（ill-typed / 未知）。
        XCTAssertTrue(MacSessionSecurityClient.isUnsafeSession([:]))
        XCTAssertTrue(MacSessionSecurityClient.isUnsafeSession(
            session(onConsole: "yes", loginDone: true)
        ))
        XCTAssertTrue(MacSessionSecurityClient.isUnsafeSession(
            session(onConsole: true, loginDone: 1)
        ))
        XCTAssertTrue(MacSessionSecurityClient.isUnsafeSession(
            session(onConsole: true, loginDone: true, screenLocked: "locked")
        ))
    }
}

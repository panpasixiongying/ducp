import CoreGraphics
import Foundation
import XCTest
@testable import Ducp

/// Task 7 fix round 3：会话安全纯分类测试。
///
/// 直接向 `MacSessionSecurityClient.isUnsafeSession(_:foregroundApplicationState:)`
/// 喂入合成会话字典与平台拥有的前台应用状态，验证 fail-closed 判定。公开的会话
/// 字典不承诺私有锁屏键，因此锁屏键缺失时锁状态未知：只有经平台验证的用户应用
/// 状态才算安全。任何缺失 / 非布尔 / 未知取值都判为不安全。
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
        // 已登录控制台会话且锁屏键缺失（macOS 未锁定的常态），有真实前台应用佐证。
        XCTAssertFalse(MacSessionSecurityClient.isUnsafeSession(
            session(onConsole: true, loginDone: true),
            foregroundApplicationState: .verifiedUserApplication
        ))
    }

    func testPresentFalseLockedKeyIsSafe() {
        // 锁屏键显式为 false：系统明确信号“未锁定”，不依赖前台应用。
        XCTAssertFalse(MacSessionSecurityClient.isUnsafeSession(
            session(onConsole: true, loginDone: true, screenLocked: false),
            foregroundApplicationState: .unavailable
        ))
    }

    // MARK: - 锁屏键缺失：必须有真实前台应用佐证

    func testEveryForegroundApplicationStateFailsClosedWhenLockKeyIsMissing() {
        let states: [(ForegroundApplicationState, Bool)] = [
            (.verifiedUserApplication, false),
            (.loginWindow, true),
            (.unavailable, true)
        ]

        for (state, expectedUnsafe) in states {
            XCTAssertEqual(
                MacSessionSecurityClient.isUnsafeSession(
                    session(onConsole: true, loginDone: true),
                    foregroundApplicationState: state
                ),
                expectedUnsafe,
                "Unexpected result for foreground state: \(state)"
            )
        }
    }

    func testMissingLockKeyWithValidForegroundIsSafe() {
        XCTAssertFalse(MacSessionSecurityClient.isUnsafeSession(
            session(onConsole: true, loginDone: true),
            foregroundApplicationState: .verifiedUserApplication
        ))
    }

    // MARK: - 不安全会话

    func testLoginNotCompletedIsUnsafe() {
        // 登录尚未完成（登录窗口）：显式 false 与键缺失都是不安全，即使有前台应用。
        XCTAssertTrue(MacSessionSecurityClient.isUnsafeSession(
            session(onConsole: true, loginDone: false),
            foregroundApplicationState: .verifiedUserApplication
        ))
        XCTAssertTrue(MacSessionSecurityClient.isUnsafeSession(
            session(onConsole: true, loginDone: nil),
            foregroundApplicationState: .verifiedUserApplication
        ))
    }

    func testOffConsoleSessionIsUnsafe() {
        // 不在控制台会话（注销中 / 切换用户 / 无 GUI 会话）。
        XCTAssertTrue(MacSessionSecurityClient.isUnsafeSession(
            session(onConsole: false, loginDone: true),
            foregroundApplicationState: .verifiedUserApplication
        ))
        XCTAssertTrue(MacSessionSecurityClient.isUnsafeSession(
            session(onConsole: nil, loginDone: true),
            foregroundApplicationState: .verifiedUserApplication
        ))
    }

    func testLockedScreenIsUnsafe() {
        XCTAssertTrue(MacSessionSecurityClient.isUnsafeSession(
            session(onConsole: true, loginDone: true, screenLocked: true),
            foregroundApplicationState: .verifiedUserApplication
        ))
    }

    func testMissingOrMalformedValuesAreUnsafe() {
        // 无会话字典（登录窗口 / 无 GUI 会话）。
        XCTAssertTrue(MacSessionSecurityClient.isUnsafeSession(
            nil,
            foregroundApplicationState: .verifiedUserApplication
        ))
        // 关键值缺失或非布尔（ill-typed / 未知）。
        XCTAssertTrue(MacSessionSecurityClient.isUnsafeSession(
            [:],
            foregroundApplicationState: .verifiedUserApplication
        ))
        XCTAssertTrue(MacSessionSecurityClient.isUnsafeSession(
            session(onConsole: "yes", loginDone: true),
            foregroundApplicationState: .verifiedUserApplication
        ))
        XCTAssertTrue(MacSessionSecurityClient.isUnsafeSession(
            session(onConsole: true, loginDone: 1),
            foregroundApplicationState: .verifiedUserApplication
        ))
        XCTAssertTrue(MacSessionSecurityClient.isUnsafeSession(
            session(onConsole: true, loginDone: true, screenLocked: "locked"),
            foregroundApplicationState: .verifiedUserApplication
        ))
    }
}

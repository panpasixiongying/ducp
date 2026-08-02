import XCTest
@testable import Ducp

final class DucpStartIssueTests: XCTestCase {
    func testPermissionStatusReportsBothGranted() {
        let status = DucpPermissionStatus(accessibilityGranted: true, inputMonitoringGranted: true)

        XCTAssertTrue(status.isGranted)
        XCTAssertEqual(status.accessibilityMessage, "辅助功能：已授权")
        XCTAssertEqual(status.inputMonitoringMessage, "输入监控：已授权")
    }

    func testPermissionStatusReportsMissingInputMonitoring() {
        let status = DucpPermissionStatus(accessibilityGranted: true, inputMonitoringGranted: false)

        XCTAssertFalse(status.isGranted)
        XCTAssertEqual(status.accessibilityMessage, "辅助功能：已授权")
        XCTAssertEqual(status.inputMonitoringMessage, "输入监控：未授权")
    }

    func testMapsMissingPermissionToActionableIssue() {
        XCTAssertEqual(
            DucpStartIssue(error: DucpPermissionError.missingPermission),
            .missingPermission
        )
    }

    func testMapsUnsafeSessionToActionableIssue() {
        XCTAssertEqual(
            DucpStartIssue(error: DucpPermissionError.unsafeSession),
            .unsafeSession
        )
    }

    func testMapsTapCreationFailureToActionableIssue() {
        XCTAssertEqual(
            DucpStartIssue(error: InputMonitorError.tapCreationFailed),
            .eventTapCreationFailed
        )
    }

    func testMapsUnexpectedErrorToUnknownIssue() {
        struct UnexpectedError: Error {}
        XCTAssertEqual(DucpStartIssue(error: UnexpectedError()), .unknown)
    }
}

import XCTest
@testable import Ducp

final class InteractionStateTests: XCTestCase {
    func testCopyArmsNextDoubleClickForSixtySeconds() {
        var state = InteractionState.idle
        let copiedAt = Date(timeIntervalSince1970: 100)
        state.recordSuccessfulCopy(at: copiedAt)

        XCTAssertEqual(state.decisionForDoubleClick(
            trigger: .nextDoubleClick,
            at: copiedAt.addingTimeInterval(59)
        ), .paste)
        XCTAssertEqual(state.decisionForDoubleClick(
            trigger: .nextDoubleClick,
            at: copiedAt.addingTimeInterval(60)
        ), .ignore)
    }

    func testConfirmationBlocksNewCopyCandidatesUntilResolved() {
        var state = InteractionState.idle
        state.beginConfirmation()

        XCTAssertTrue(state.suspendsCopyMonitoring)
        state.resolveConfirmation(paste: false)
        XCTAssertFalse(state.suspendsCopyMonitoring)
    }
}

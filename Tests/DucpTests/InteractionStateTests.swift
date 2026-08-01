import XCTest
@testable import Ducp

final class InteractionStateTests: XCTestCase {
    func testCopyArmsNextDoubleClickForSixtySeconds() {
        let copiedAt = Date(timeIntervalSince1970: 100)

        // Each assertion uses an independently armed state so the eligibility
        // check at expiration is not biased by a prior call consuming the
        // armed candidate (which would already have reset to .idle).
        var beforeExpiry = InteractionState.idle
        beforeExpiry.recordSuccessfulCopy(at: copiedAt)
        XCTAssertEqual(beforeExpiry.decisionForDoubleClick(
            trigger: .nextDoubleClick,
            at: copiedAt.addingTimeInterval(59)
        ), .paste)

        var atExpiry = InteractionState.idle
        atExpiry.recordSuccessfulCopy(at: copiedAt)
        XCTAssertEqual(atExpiry.decisionForDoubleClick(
            trigger: .nextDoubleClick,
            at: copiedAt.addingTimeInterval(60)
        ), .ignore)
    }

    func testNextDoubleClickConsumesArmedState() {
        var state = InteractionState.idle
        let copiedAt = Date(timeIntervalSince1970: 100)
        state.recordSuccessfulCopy(at: copiedAt)

        XCTAssertEqual(state.decisionForDoubleClick(
            trigger: .nextDoubleClick,
            at: copiedAt.addingTimeInterval(10)
        ), .paste)

        // The armed candidate was consumed; a second click before the window
        // expires must no longer paste.
        XCTAssertEqual(state.decisionForDoubleClick(
            trigger: .nextDoubleClick,
            at: copiedAt.addingTimeInterval(20)
        ), .ignore)
    }

    func testConfirmationBlocksNewCopyCandidatesUntilResolved() {
        var state = InteractionState.idle
        state.beginConfirmation()

        XCTAssertTrue(state.suspendsCopyMonitoring)
        state.resolveConfirmation(paste: false)
        XCTAssertFalse(state.suspendsCopyMonitoring)
    }

    func testAwaitingConfirmationIgnoresBothTriggers() {
        var state = InteractionState.idle
        state.beginConfirmation()
        let at = Date(timeIntervalSince1970: 100)

        XCTAssertEqual(state.decisionForDoubleClick(trigger: .nextDoubleClick, at: at), .ignore)
        XCTAssertEqual(state.decisionForDoubleClick(trigger: .shiftDoubleClick, at: at), .ignore)
        XCTAssertTrue(state.suspendsCopyMonitoring)
    }

    func testRecordSuccessfulCopyDuringConfirmationDoesNotRearm() {
        var state = InteractionState.idle
        state.beginConfirmation()

        state.recordSuccessfulCopy(at: Date(timeIntervalSince1970: 100))

        XCTAssertTrue(state.suspendsCopyMonitoring)
        XCTAssertEqual(state.decisionForDoubleClick(
            trigger: .nextDoubleClick,
            at: Date(timeIntervalSince1970: 200)
        ), .ignore)
        XCTAssertEqual(state.decisionForDoubleClick(
            trigger: .shiftDoubleClick,
            at: Date(timeIntervalSince1970: 200)
        ), .ignore)
    }
}

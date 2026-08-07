import XCTest
@testable import Ducp

final class TextSelectionSnapshotTests: XCTestCase {
    func testChangedNonEmptySelectionIsAContactCopyCandidate() {
        let before = TextSelectionSnapshot(
            selectedText: "",
            selectedRange: nil,
            processIdentifier: 42
        )
        let after = TextSelectionSnapshot(
            selectedText: "key=value",
            selectedRange: NSRange(location: 0, length: 9),
            processIdentifier: 42
        )

        XCTAssertTrue(after.isNewSelection(comparedTo: before))
    }

    func testUnchangedSelectionDoesNotScheduleAnotherCopy() {
        let snapshot = TextSelectionSnapshot(
            selectedText: "same",
            selectedRange: NSRange(location: 4, length: 4),
            processIdentifier: 42
        )

        XCTAssertFalse(snapshot.isNewSelection(comparedTo: snapshot))
    }

    func testEmptySelectionNeverBecomesCopyCandidate() {
        let snapshot = TextSelectionSnapshot(
            selectedText: "",
            selectedRange: nil,
            processIdentifier: 42
        )

        XCTAssertFalse(snapshot.isNewSelection(comparedTo: nil))
    }
}

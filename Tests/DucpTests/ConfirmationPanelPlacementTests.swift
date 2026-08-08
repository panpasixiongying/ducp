import AppKit
import XCTest
@testable import Ducp

final class ConfirmationPanelPlacementTests: XCTestCase {
    func testClampsPanelIntoVisibleFrameAtTopRightEdge() {
        let origin = ConfirmationPanelPlacement.origin(
            requested: CGPoint(x: 1_430, y: 890),
            panelSize: CGSize(width: 170, height: 44),
            visibleFrame: CGRect(x: 0, y: 0, width: 1_440, height: 900)
        )

        XCTAssertEqual(origin, CGPoint(x: 1_270, y: 856))
    }
}

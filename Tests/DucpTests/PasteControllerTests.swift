import XCTest
@testable import Ducp

/// Task 5 粘贴控制器测试替身：postPaste 必然失败，用于断言错误向调用方传播。
private final class FailingKeyboardPoster: KeyboardEventPosting {
    func postCopy() throws { throw KeyboardEventPostingError.eventCreationFailed }
    func postPaste() throws { throw KeyboardEventPostingError.eventCreationFailed }
}

final class PasteControllerTests: XCTestCase {
    func testImmediatePastePostsExactlyOnePasteEvent() throws {
        let poster = FakeKeyboardPoster()
        let result = try PasteController(poster: poster, eligibility: FakeEligibility()).requestPaste(action: .immediate)

        XCTAssertEqual(result, .posted)
        XCTAssertEqual(poster.pasteCount, 1)
    }

    func testConfirmRequestDoesNotPost() throws {
        let poster = FakeKeyboardPoster()
        let result = try PasteController(poster: poster, eligibility: FakeEligibility()).requestPaste(action: .confirm)

        XCTAssertEqual(result, .needsConfirmation)
        XCTAssertEqual(poster.pasteCount, 0)
    }

    func testConfirmPastePostsExactlyOneEvent() throws {
        let poster = FakeKeyboardPoster()
        let controller = PasteController(poster: poster, eligibility: FakeEligibility())

        _ = try controller.requestPaste(action: .confirm)
        let result = try controller.confirmPaste()

        XCTAssertEqual(result, .posted)
        XCTAssertEqual(poster.pasteCount, 1)
    }

    func testCancelConfirmationDoesNotPost() throws {
        let poster = FakeKeyboardPoster()
        let controller = PasteController(poster: poster, eligibility: FakeEligibility())

        _ = try controller.requestPaste(action: .confirm)
        controller.cancelPaste()

        XCTAssertEqual(poster.pasteCount, 0)
    }

    func testPostPasteFailureThrows() {
        let controller = PasteController(poster: FailingKeyboardPoster(), eligibility: FakeEligibility())
        XCTAssertThrowsError(try controller.requestPaste(action: .immediate))
    }

    func testConfirmPastePreservesKeyboardEventErrorThroughEligibilityBoundary() {
        let controller = PasteController(poster: FailingKeyboardPoster(), eligibility: FakeEligibility())

        _ = try? controller.requestPaste(action: .confirm)
        XCTAssertThrowsError(try controller.confirmPaste())
    }

    // MARK: - 资格边界

    func testImmediatePasteBlockedWhenIneligible() throws {
        let poster = FakeKeyboardPoster()
        let controller = PasteController(poster: poster, eligibility: FakeEligibility(isEligible: false))

        let result = try controller.requestPaste(action: .immediate)

        XCTAssertEqual(result, .unavailable)
        XCTAssertEqual(poster.pasteCount, 0)
    }

    func testConfirmPasteBlockedWhenIneligible() throws {
        let poster = FakeKeyboardPoster()
        let controller = PasteController(poster: poster, eligibility: FakeEligibility(isEligible: false))

        let result = try controller.confirmPaste()

        XCTAssertEqual(result, .unavailable)
        XCTAssertEqual(poster.pasteCount, 0)
    }

    func testConfirmPasteRechecksEligibilityAtBoundary() throws {
        let eligibility = FakeEligibility(isEligible: true)
        let poster = FakeKeyboardPoster()
        let controller = PasteController(poster: poster, eligibility: eligibility)

        _ = try controller.requestPaste(action: .confirm)
        // 确认等待期间资格失效：最终 confirmPaste 不再发送事件。
        eligibility.isEligible = false
        let result = try controller.confirmPaste()

        XCTAssertEqual(result, .unavailable)
        XCTAssertEqual(poster.pasteCount, 0)
    }
}

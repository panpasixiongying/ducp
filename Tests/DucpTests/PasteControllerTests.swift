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
        let result = try PasteController(poster: poster).requestPaste(action: .immediate)

        XCTAssertEqual(result, .posted)
        XCTAssertEqual(poster.pasteCount, 1)
    }

    func testConfirmRequestDoesNotPost() throws {
        let poster = FakeKeyboardPoster()
        let result = try PasteController(poster: poster).requestPaste(action: .confirm)

        XCTAssertEqual(result, .needsConfirmation)
        XCTAssertEqual(poster.pasteCount, 0)
    }

    func testConfirmPastePostsExactlyOneEvent() throws {
        let poster = FakeKeyboardPoster()
        let controller = PasteController(poster: poster)

        _ = try controller.requestPaste(action: .confirm)
        let result = try controller.confirmPaste()

        XCTAssertEqual(result, .posted)
        XCTAssertEqual(poster.pasteCount, 1)
    }

    func testCancelConfirmationDoesNotPost() throws {
        let poster = FakeKeyboardPoster()
        let controller = PasteController(poster: poster)

        _ = try controller.requestPaste(action: .confirm)
        controller.cancelPaste()

        XCTAssertEqual(poster.pasteCount, 0)
    }

    func testPostPasteFailureThrows() {
        let controller = PasteController(poster: FailingKeyboardPoster())
        XCTAssertThrowsError(try controller.requestPaste(action: .immediate))
    }
}

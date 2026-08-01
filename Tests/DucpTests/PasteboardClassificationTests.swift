import XCTest
@testable import Ducp

final class PasteboardClassificationTests: XCTestCase {
    // MARK: - 非文本保护（FakeClipboard 语义）

    func testNonTextPayloadIsNeverRewritten() {
        let clipboard = FakeClipboard(
            changeCount: 7,
            payloadKind: .containsNonText,
            text: "URL: https://example.com"
        )

        XCTAssertFalse(clipboard.canReplaceTextRepresentations)
        XCTAssertEqual(clipboard.changeCount, 7)
    }

    func testTextOnlyPayloadCanReplaceTextRepresentations() {
        let clipboard = FakeClipboard(changeCount: 2, payloadKind: .textOnly, text: "Key: ducp")

        XCTAssertTrue(clipboard.canReplaceTextRepresentations)
    }

    func testEmptyPayloadCannotReplaceTextRepresentations() {
        let clipboard = FakeClipboard(changeCount: 3, payloadKind: .empty, text: nil)

        XCTAssertFalse(clipboard.canReplaceTextRepresentations)
    }

    func testReplaceTextRepresentationsRecordsReplacedText() {
        let clipboard = FakeClipboard(changeCount: 2, payloadKind: .textOnly, text: "Key: ducp")
        clipboard.replaceTextRepresentations(with: "ducp")

        XCTAssertEqual(clipboard.replacedText, "ducp")
        XCTAssertEqual(clipboard.plainText(), "ducp")
    }

    // MARK: - 载荷分类（纯函数）

    func testStringRtfHtmlOnlyIsTextOnly() {
        XCTAssertEqual(
            ClipboardPayloadKind.classify(utis: [
                "public.utf8-plain-text",
                "public.rtf",
                "public.html",
            ]),
            .textOnly
        )
    }

    func testLegacyTextPasteboardTypesAreTextOnly() {
        // NSPasteboard 为文本表示暴露旧式别名：写入 .string 必带 NSStringPboardType，
        // 写入 .rtf 必带 NeXT RTF 类型，富文本复制还带 UTF-16 与内部 ut16 风味。
        XCTAssertEqual(
            ClipboardPayloadKind.classify(utis: [
                "public.utf8-plain-text",
                "NSStringPboardType",
                "public.rtf",
                "NeXT Rich Text Format v1.0 pasteboard type",
                "public.utf16-external-plain-text",
                "CorePasteboardFlavorType 0x75743136",
            ]),
            .textOnly
        )
    }

    func testEmptyUTIListIsEmpty() {
        XCTAssertEqual(ClipboardPayloadKind.classify(utis: []), .empty)
    }

    func testNonTextUTIsClassifyAsContainsNonText() {
        for uti in ["public.file-url", "public.png", "public.tiff", "com.adobe.pdf", "com.apple.rtfd"] {
            XCTAssertEqual(
                ClipboardPayloadKind.classify(utis: [uti]),
                .containsNonText,
                "UTI: \(uti)"
            )
        }
    }

    func testUnknownUTIClassifiesAsContainsNonText() {
        XCTAssertEqual(
            ClipboardPayloadKind.classify(utis: ["com.example.custom-payload"]),
            .containsNonText
        )
    }

    func testMixedTextAndUnknownUTIIsContainsNonText() {
        XCTAssertEqual(
            ClipboardPayloadKind.classify(utis: [
                "public.utf8-plain-text",
                "com.example.custom-payload",
            ]),
            .containsNonText
        )
    }
}

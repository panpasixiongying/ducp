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
        let replaced = clipboard.replaceTextRepresentations(with: "ducp")

        XCTAssertTrue(replaced)
        XCTAssertEqual(clipboard.replacedText, "ducp")
        XCTAssertEqual(clipboard.plainText(), "ducp")
    }

    func testReplaceTextRepresentationsOnNonTextIsNoOpAndReturnsFalse() {
        let clipboard = FakeClipboard(
            changeCount: 7,
            payloadKind: .containsNonText,
            text: "URL: https://example.com"
        )
        let replaced = clipboard.replaceTextRepresentations(with: "ducp")

        XCTAssertFalse(replaced)
        XCTAssertNil(clipboard.replacedText)
        XCTAssertEqual(clipboard.plainText(), "URL: https://example.com")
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
        for uti in ["public.file-url", "public.png", "public.tiff", "com.adobe.pdf", "com.apple.flat-rtfd"] {
            XCTAssertEqual(
                ClipboardPayloadKind.classify(utis: [uti]),
                .containsNonText,
                "UTI: \(uti)"
            )
        }
    }

    func testLegacyRTFDPasteboardTypeIsContainsNonText() {
        // 实测写入 RTFD 数据时类型表为 ["com.apple.flat-rtfd", "NeXT RTFD pasteboard type"]，
        // 二者都不是文本表示，必须按非文本处理。
        XCTAssertEqual(
            ClipboardPayloadKind.classify(utis: ["com.apple.flat-rtfd", "NeXT RTFD pasteboard type"]),
            .containsNonText
        )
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

    // MARK: - fail-closed 决策（changeCount 竞态）

    func testCanRewriteTextOnlyWithUnchangedChangeCount() {
        XCTAssertTrue(
            ClipboardPayloadKind.canRewriteTextRepresentations(
                kind: .textOnly,
                snapshotChangeCount: 5,
                currentChangeCount: 5
            )
        )
    }

    func testCannotRewriteWhenChangeCountAdvanced() {
        // 快照之后剪贴板被并发改写：任何情况下都不得清空/改写。
        XCTAssertFalse(
            ClipboardPayloadKind.canRewriteTextRepresentations(
                kind: .textOnly,
                snapshotChangeCount: 5,
                currentChangeCount: 6
            )
        )
    }

    func testCannotRewriteNonTextEvenWithUnchangedChangeCount() {
        XCTAssertFalse(
            ClipboardPayloadKind.canRewriteTextRepresentations(
                kind: .containsNonText,
                snapshotChangeCount: 5,
                currentChangeCount: 5
            )
        )
    }

    func testCannotRewriteEmptyEvenWithUnchangedChangeCount() {
        XCTAssertFalse(
            ClipboardPayloadKind.canRewriteTextRepresentations(
                kind: .empty,
                snapshotChangeCount: 5,
                currentChangeCount: 5
            )
        )
    }

    // MARK: - 文本表示改写计划（现代与旧式一致的安全路径）

    func testRewritePlanModernRichText() {
        // 现代 RTF + HTML：RTF 写入同时覆盖 NeXT RTF 与 UTF-16 风味，因此不需要
        // 单独的 UTF-16 external 写入。
        let plan = TextRewritePlan.plan(utis: [
            "public.utf8-plain-text",
            "public.rtf",
            "public.html",
        ])
        XCTAssertTrue(plan.writeRTF)
        XCTAssertTrue(plan.writeHTML)
        XCTAssertFalse(plan.writeUTF16External)
        XCTAssertFalse(plan.writeUTF16Plain)
        XCTAssertFalse(plan.writePlainText)
    }

    func testRewritePlanLegacyOnlyRTFIsPreservedNotDowngraded() {
        // 旧式-only RTF 载荷：只含 NeXT RTF 类型。改写计划必须重建 RTF，而不是
        // 退化为纯文本。
        let plan = TextRewritePlan.plan(utis: ["NeXT Rich Text Format v1.0 pasteboard type"])
        XCTAssertTrue(plan.writeRTF)
    }

    func testRewritePlanLegacyRTFPlusUtf16Flavors() {
        // 富文本复制的完整类型表（现代 + 旧式）：RTF 写入已覆盖 UTF-16 external 与
        // CorePasteboard "ut16"，不需要单独重建。
        let plan = TextRewritePlan.plan(utis: [
            "public.utf8-plain-text",
            "NSStringPboardType",
            "public.rtf",
            "NeXT Rich Text Format v1.0 pasteboard type",
            "public.utf16-external-plain-text",
            "CorePasteboardFlavorType 0x75743136",
        ])
        XCTAssertTrue(plan.writeRTF)
        XCTAssertFalse(plan.writeUTF16External)
    }

    func testRewritePlanUTF16ExternalOnly() {
        let plan = TextRewritePlan.plan(utis: ["public.utf16-external-plain-text"])
        XCTAssertTrue(plan.writeUTF16External)
        XCTAssertFalse(plan.writeRTF)
    }

    func testRewritePlanCorePasteboardUt16Only() {
        let plan = TextRewritePlan.plan(utis: ["CorePasteboardFlavorType 0x75743136"])
        XCTAssertTrue(plan.writeUTF16External)
    }

    func testRewritePlanUTF16PlainOnly() {
        let plan = TextRewritePlan.plan(utis: ["public.utf16-plain-text"])
        XCTAssertTrue(plan.writeUTF16Plain)
    }

    func testRewritePlanPlainTextAlias() {
        let plan = TextRewritePlan.plan(utis: ["public.plain-text"])
        XCTAssertTrue(plan.writePlainText)
    }

    func testRewritePlanLegacyStringOnlyHasNoRtf() {
        let plan = TextRewritePlan.plan(utis: ["NSStringPboardType"])
        XCTAssertFalse(plan.writeRTF)
        XCTAssertFalse(plan.writeHTML)
        XCTAssertFalse(plan.writeUTF16External)
        XCTAssertFalse(plan.writeUTF16Plain)
        XCTAssertFalse(plan.writePlainText)
    }
}

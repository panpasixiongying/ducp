import XCTest
@testable import Ducp

final class KeyContentExtractorTests: XCTestCase {
    // MARK: - 规则 1：短选区、单行选区、不超过 120 个非空白字符的选区原样保留

    func testShortSelectionIsPreserved() {
        XCTAssertEqual(
            KeyContentExtractor().resolvedText(from: "只复制这里", strategy: .keyContent),
            "只复制这里"
        )
    }

    func testSingleLineSelectionIsPreservedEvenWhenLong() {
        let text = String(repeating: "很长的单行文本。", count: 30)
        XCTAssertEqual(
            KeyContentExtractor().resolvedText(from: text, strategy: .keyContent),
            text
        )
    }

    func testExactlyOneHundredTwentyNonWhitespaceCharactersIsPreserved() {
        // “字”×112 贡献 112 个非空白字符，“Key: keep” 贡献 8 个，合计恰好 120。
        let filler = String(repeating: "字", count: 112)
        let text = filler + "\nKey: keep"
        XCTAssertEqual(
            KeyContentExtractor().resolvedText(from: text, strategy: .keyContent),
            text
        )
    }

    func testOneHundredTwentyOneNonWhitespaceCharactersTriggersExtraction() {
        // 合计 121 个非空白字符，跨过阈值后只保留明确值。
        let filler = String(repeating: "字", count: 113)
        let text = filler + "\nKey: keep"
        XCTAssertEqual(
            KeyContentExtractor().resolvedText(from: text, strategy: .keyContent),
            "keep"
        )
    }

    // MARK: - 规则 2/3/4：长选区只提取明确值，无匹配时保留原文

    func testLongSelectionExtractsExplicitValuesInSourceOrder() {
        let text = """
        说明文字足够长以超过一百二十个非空白字符，且不应被当成关键内容。说明文字足够长以超过一百二十个非空白字符，且不应被当成关键内容。说明文字足够长以超过一百二十个非空白字符，且不应被当成关键内容。\n
        URL: https://example.com/path\n
        Key: ducp-42\n
        """
        XCTAssertEqual(
            KeyContentExtractor().resolvedText(from: text, strategy: .keyContent),
            "https://example.com/path\nducp-42"
        )
    }

    func testLongUnstructuredTextIsPreserved() {
        let text = String(repeating: "没有明确字段的完整句子。", count: 20)
        XCTAssertEqual(KeyContentExtractor().resolvedText(from: text, strategy: .keyContent), text)
    }

    func testLongMultilineUnstructuredTextIsPreserved() {
        let text = String(repeating: "没有明确字段的完整句子。\n", count: 20)
        XCTAssertEqual(KeyContentExtractor().resolvedText(from: text, strategy: .keyContent), text)
    }

    func testEntireSelectionIgnoresExtractionRules() {
        let text = String(repeating: "说明文字。", count: 30) + "\nKey: ducp-42"
        XCTAssertEqual(
            KeyContentExtractor().resolvedText(from: text, strategy: .entireSelection),
            text
        )
    }

    // MARK: - 电子邮箱、电话、围栏代码块

    func testEmailAddressIsExtracted() {
        let text = longText(appending: "请联系 user@example.com 获取更多信息。")
        XCTAssertEqual(
            KeyContentExtractor().resolvedText(from: text, strategy: .keyContent),
            "user@example.com"
        )
    }

    func testPhoneNumberIsExtracted() {
        let text = longText(appending: "联系电话：(415) 555-2671")
        XCTAssertEqual(
            KeyContentExtractor().resolvedText(from: text, strategy: .keyContent),
            "(415) 555-2671"
        )
    }

    func testFencedCodeBlockContentIsExtracted() {
        let text = longText(appending: "```swift\nlet key = \"ducp\"\nlet value = 42\n```")
        XCTAssertEqual(
            KeyContentExtractor().resolvedText(from: text, strategy: .keyContent),
            "let key = \"ducp\"\nlet value = 42"
        )
    }

    // MARK: - 列表项

    func testListItemsAreExtractedInSourceOrder() {
        let text = longText(appending: "- 苹果\n- 香蕉\n- 橙子")
        XCTAssertEqual(
            KeyContentExtractor().resolvedText(from: text, strategy: .keyContent),
            "苹果\n香蕉\n橙子"
        )
    }

    func testNumberedListItemsAreExtracted() {
        let text = longText(appending: "1. 苹果\n2. 香蕉")
        XCTAssertEqual(
            KeyContentExtractor().resolvedText(from: text, strategy: .keyContent),
            "苹果\n香蕉"
        )
    }

    // MARK: - 表格单元格

    func testTableCellsAreExtractedInRowMajorOrder() {
        let text = longText(appending: "| 字段 | 值 |\n| --- | --- |\n| token | abc-123 |\n| secret | xyz-789 |")
        XCTAssertEqual(
            KeyContentExtractor().resolvedText(from: text, strategy: .keyContent),
            "字段\n值\ntoken\nabc-123\nsecret\nxyz-789"
        )
    }

    // MARK: - 中文字段标签与去重

    func testChineseFieldLabelsAreExtracted() {
        let text = longText(appending: "关键词：apple\n链接：https://example.com")
        XCTAssertEqual(
            KeyContentExtractor().resolvedText(from: text, strategy: .keyContent),
            "apple\nhttps://example.com"
        )
    }

    func testDuplicateValuesKeepFirstOccurrenceInSourceOrder() {
        let text = longText(appending: "URL: https://example.com/a\nuser@example.com\nhttps://example.com/a\nKey: dup-value\nKey: dup-value")
        XCTAssertEqual(
            KeyContentExtractor().resolvedText(from: text, strategy: .keyContent),
            "https://example.com/a\nuser@example.com\ndup-value"
        )
    }

    // MARK: - 测试工具

    /// 返回“填充行（保证超过 120 个非空白字符）+ 目标行”的多行文本。
    private func longText(appending line: String) -> String {
        String(repeating: "说明文字足够长以超过一百二十个非空白字符。", count: 6) + "\n" + line
    }
}

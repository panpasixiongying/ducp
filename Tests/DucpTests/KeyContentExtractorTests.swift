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

    func testFencedCodeWithIndentedClosingFenceIsRecognized() {
        // 闭合围栏允许至多 3 个前导空格，缩进的闭合围栏仍应闭合代码块。
        let text = longText(appending: "```\n- https://example.com\n- user@example.com\n   ```")
        XCTAssertEqual(
            KeyContentExtractor().resolvedText(from: text, strategy: .keyContent),
            "- https://example.com\n- user@example.com"
        )
    }

    func testFencedCodeContentIsNotReExtractedForNestedPatterns() {
        // 代码块内的 URL、列表项、邮箱都属于代码值，不能再次被独立提取。
        let text = longText(appending: "```\nURL: https://example.com/nested\n- 列表项\nuser@example.com\n```")
        XCTAssertEqual(
            KeyContentExtractor().resolvedText(from: text, strategy: .keyContent),
            "URL: https://example.com/nested\n- 列表项\nuser@example.com"
        )
    }

    func testFencedCodeIsNotClosedByInlineBackticks() {
        // 行内反引号不能闭合代码块，块内 URL/列表仍属代码值。
        let text = longText(appending: "```\nlet url = \"https://example.com\"\n文本里的 ``` 反引号\n- 仍在代码块内\n```")
        XCTAssertEqual(
            KeyContentExtractor().resolvedText(from: text, strategy: .keyContent),
            "let url = \"https://example.com\"\n文本里的 ``` 反引号\n- 仍在代码块内"
        )
    }

    func testInlineBackticksDoNotOpenFencedCode() {
        // 起止围栏都必须锚定在行首；行中反引号不能把后续 URL 吞进代码块。
        let text = longText(appending: "这里有三反引号 ``` 出现在行中\nURL: https://example.com\n更多 ``` 行")
        XCTAssertEqual(
            KeyContentExtractor().resolvedText(from: text, strategy: .keyContent),
            "https://example.com"
        )
    }

    func testUnclosedFenceRunsToEndOfTextAsCode() {
        // CommonMark：未闭合的围栏把剩余内容都视为代码值，避免嵌套 URL/列表被提取。
        let text = longText(appending: "```\n- item https://example.com\n    ```\n后文")
        XCTAssertEqual(
            KeyContentExtractor().resolvedText(from: text, strategy: .keyContent),
            "- item https://example.com\n    ```\n后文"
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

    func testTableWithoutOuterPipesIsExtracted() {
        // 无外边框管道但含分隔行的 Markdown 表格也应被识别。
        let text = longText(appending: "字段 | 值\n--- | ---\ntoken | abc-123")
        XCTAssertEqual(
            KeyContentExtractor().resolvedText(from: text, strategy: .keyContent),
            "字段\n值\ntoken\nabc-123"
        )
    }

    func testTableLastCellWithoutTrailingPipeIsExtracted() {
        // 最后一个单元格没有尾部管道时仍应被提取。
        let text = longText(appending: "| 字段 | 值 |\n| --- | --- |\n| token | abc-123")
        XCTAssertEqual(
            KeyContentExtractor().resolvedText(from: text, strategy: .keyContent),
            "字段\n值\ntoken\nabc-123"
        )
    }

    func testMixedPipeStyleTableCellsKeepSourceOrder() {
        // 混合风格（无外边框、无尾管道、无首管道）的表格单元格，只要列数与分隔行
        // 一致，就按来源顺序输出。
        let text = longText(appending: "a | b | c\n--- | --- | ---\nd | e | f\ng | h | i")
        XCTAssertEqual(
            KeyContentExtractor().resolvedText(from: text, strategy: .keyContent),
            "a\nb\nc\nd\ne\nf\ng\nh\ni"
        )
    }

    func testPipeRowsWithoutSeparatorAreNotTreatedAsTable() {
        // 只有表头和数据行、缺少分隔行时，`|` 行只是普通散文，不提取单元格。
        let text = longText(appending: "字段 | 值\ntoken | abc-123")
        XCTAssertEqual(
            KeyContentExtractor().resolvedText(from: text, strategy: .keyContent),
            text
        )
    }

    func testPipeDelimitedProseIsNotTreatedAsTable() {
        // 没有分隔行的普通散文即使包含 `A | B` 也不算表格，应原样保留。
        let text = longText(appending: "这里是一段包含 A | B 的普通散文，不是表格。")
        XCTAssertEqual(
            KeyContentExtractor().resolvedText(from: text, strategy: .keyContent),
            text
        )
    }

    func testUrlContainingPipeIsExtractedAsUrlNotTableCell() {
        // URL 里的 `|` 不应被当作表格分隔符；URL 仍作为整体被提取。
        let text = longText(appending: "详见 https://example.com/page?a|b 的说明。")
        XCTAssertEqual(
            KeyContentExtractor().resolvedText(from: text, strategy: .keyContent),
            "https://example.com/page?a|b"
        )
    }

    func testColonAlignedSeparatorRowIsRecognized() {
        // 冒号对齐的分隔行（:--- / ---:）也是合法 Markdown 表格分隔行。
        let text = longText(appending: "| 字段 | 值 |\n| :--- | ---: |\n| token | abc-123 |")
        XCTAssertEqual(
            KeyContentExtractor().resolvedText(from: text, strategy: .keyContent),
            "字段\n值\ntoken\nabc-123"
        )
    }

    func testBlankLineBreaksTableBlock() {
        // 空行会断开表格块：分隔行之后隔了空行的 `|` 行不算表格数据。
        let text = longText(appending: "字段 | 值\n--- | ---\n\ntoken | abc-123")
        XCTAssertEqual(
            KeyContentExtractor().resolvedText(from: text, strategy: .keyContent),
            "字段\n值"
        )
    }

    func testTableWithBlankHeaderCellIsExtracted() {
        // 空表头单元格是合法结构列：列数按结构计数（含空单元格），表头不应被拒绝，
        // 也不应因此截断数据行；提取输出只保留非空单元格值。
        let text = longText(appending: "| A |  | C |\n| - | - | - |\n| 1 | 2 | 3 |")
        XCTAssertEqual(
            KeyContentExtractor().resolvedText(from: text, strategy: .keyContent),
            "A\nC\n1\n2\n3"
        )
    }

    func testTableWithBlankDataCellIsExtracted() {
        // 空数据单元格同属合法结构列：数据行列数仍与分隔行一致，不应被截断；空值
        // 不进入输出。
        let text = longText(appending: "| A | B | C |\n| - | - | - |\n| 1 |  | 3 |")
        XCTAssertEqual(
            KeyContentExtractor().resolvedText(from: text, strategy: .keyContent),
            "A\nB\nC\n1\n3"
        )
    }

    func testTableDataRowsWithMismatchedColumnCountAreExcluded() {
        // 数据行列数与分隔行不一致时不属于该表格，不产出单元格，并中断数据行。
        let text = longText(appending: "字段 | 值\n--- | ---\ntoken | abc-123\na | b | c")
        XCTAssertEqual(
            KeyContentExtractor().resolvedText(from: text, strategy: .keyContent),
            "字段\n值\ntoken\nabc-123"
        )
    }

    func testPipeProseBeforeTableIsNotExtractedAsCells() {
        // 回归：紧邻表头的含 `|` 散文行即使与表格行连续，也不是表格单元格。
        let text = longText(appending: "A | B\n字段 | 值\n--- | ---\ntoken | abc-123")
        XCTAssertEqual(
            KeyContentExtractor().resolvedText(from: text, strategy: .keyContent),
            "字段\n值\ntoken\nabc-123"
        )
    }

    func testPipeUrlBeforeTableIsNotSplitIntoCells() {
        // 回归：紧邻表头的含 `|` URL 行只作为 URL 提取，不被拆成表格单元格。
        let text = longText(appending: "https://example.com/page?a|b\n字段 | 值\n--- | ---\ntoken | abc-123")
        XCTAssertEqual(
            KeyContentExtractor().resolvedText(from: text, strategy: .keyContent),
            "https://example.com/page?a|b\n字段\n值\ntoken\nabc-123"
        )
    }

    func testMixedBlockWithProseAndPipeUrlBeforeTableKeepsOnlyGenuineCells() {
        // 回归（P2）：表格前紧邻的散文 `A | B` 与含 `|` 的 URL 即使在同一连续候选
        // 块里，也不被拆成表格单元格；只有真正的表格单元格（及 URL 本身）被提取。
        let text = longText(appending: """
        A | B
        https://example.com/page?a|b
        字段 | 值
        --- | ---
        token | abc-123
        """)
        XCTAssertEqual(
            KeyContentExtractor().resolvedText(from: text, strategy: .keyContent),
            "https://example.com/page?a|b\n字段\n值\ntoken\nabc-123"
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

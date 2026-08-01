import Foundation

/// 对纯文本剪贴板表示应用本地、确定性的关键内容提取规则。
///
/// 仅当策略为 `keyContent`、选区为多行且非空白字符超过 120 个时才进入提取路径；
/// 其余情况（`entireSelection`、单行、短选区）原样返回输入。提取只识别设计规格中
/// 列出的明确模式——字段标签、URL、电子邮箱、电话号码、围栏代码块、列表项和表格
/// 单元格——不使用 AI、网络或语义理解，也不改写字数剪贴板以外的表示。
struct KeyContentExtractor {
    func resolvedText(from text: String, strategy: TextStrategy) -> String {
        guard strategy == .keyContent,
              nonWhitespaceCount(in: text) > 120,
              !isSingleLine(text) else {
            return text
        }

        let matches = explicitMatches(in: text)
        return matches.isEmpty ? text : matches.joined(separator: "\n")
    }

    // MARK: - 门限判定

    private func nonWhitespaceCount(in text: String) -> Int {
        text.reduce(into: 0) { count, character in
            if !character.isWhitespace { count += 1 }
        }
    }

    private func isSingleLine(_ text: String) -> Bool {
        !text.contains(where: \.isNewline)
    }

    // MARK: - 显式值提取

    private struct Match {
        let range: NSRange
        let value: String
    }

    private func explicitMatches(in text: String) -> [String] {
        let codeBlocks = matches(pattern: Self.codeBlockPattern, in: text, valueGroup: 1)

        var found: [Match] = []
        found.append(contentsOf: matches(pattern: Self.fieldLabelPattern, in: text, valueGroup: 2))
        found.append(contentsOf: matches(pattern: Self.urlPattern, in: text, valueGroup: 0))
        found.append(contentsOf: matches(pattern: Self.emailPattern, in: text, valueGroup: 0))
        found.append(contentsOf: matches(pattern: Self.phonePattern, in: text, valueGroup: 0))
        found.append(contentsOf: matches(pattern: Self.listItemPattern, in: text, valueGroup: 1))
        found.append(contentsOf: tableCellMatches(in: text))

        // 代码块内的所有内容都属于代码值本身，不再作为独立匹配。
        found = found.filter { match in
            !codeBlocks.contains { block in
                block.range.location <= match.range.location
                    && match.range.location + match.range.length
                        <= block.range.location + block.range.length
            }
        }

        // 按来源位置排序；精确重复值只保留第一次。
        let ordered = (codeBlocks + found).sorted { $0.range.location < $1.range.location }

        var seen = Set<String>()
        var values: [String] = []
        for match in ordered {
            let value = match.value.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !value.isEmpty else { continue }
            if seen.insert(value).inserted {
                values.append(value)
            }
        }
        return values
    }

    private func matches(pattern: NSRegularExpression, in text: String, valueGroup: Int) -> [Match] {
        let ns = text as NSString
        let fullRange = NSRange(location: 0, length: ns.length)
        return pattern.matches(in: text, range: fullRange).compactMap { match in
            let valueRange = match.range(at: valueGroup)
            guard valueRange.location != NSNotFound else { return nil }
            return Match(range: match.range, value: ns.substring(with: valueRange))
        }
    }

    private func tableCellMatches(in text: String) -> [Match] {
        let ns = text as NSString
        var result: [Match] = []

        // 连续含 `|` 的行构成一个候选行块；只有块内出现 Markdown 分隔行（单元格只由
        // `-`/`:`/`|` 与空白组成）时才算表格。否则 `|` 只是普通散文或 URL 的一部分，
        // 不产出单元格。不含 `|` 的行（包括空行）会断开表格块。
        var block: [NSRange] = []

        func flushBlock() {
            if block.contains(where: { Self.isSeparatorTableRow(ns.substring(with: $0)) }) {
                for rowRange in block {
                    let rowText = ns.substring(with: rowRange)
                    guard !Self.isSeparatorTableRow(rowText) else { continue }

                    let rowNS = rowText as NSString
                    let rowLength = NSRange(location: 0, length: rowNS.length)
                    for cell in Self.tableCellPattern.matches(in: rowText, range: rowLength) {
                        let valueRange = cell.range(at: 1)
                        guard valueRange.location != NSNotFound else { continue }
                        let value = rowNS.substring(with: valueRange)
                        // 用单元格内容自身的偏移作为绝对位置，供排序与代码块过滤使用。
                        let absolute = NSRange(
                            location: rowRange.location + valueRange.location,
                            length: valueRange.length
                        )
                        result.append(Match(range: absolute, value: value))
                    }
                }
            }
            block = []
        }

        var index = 0
        let length = ns.length
        while index < length {
            var start = 0, end = 0, contentsEnd = 0
            ns.getLineStart(&start, end: &end, contentsEnd: &contentsEnd, for: NSRange(location: index, length: 0))
            let lineText = ns.substring(with: NSRange(location: start, length: contentsEnd - start))
            if lineText.contains("|") {
                block.append(NSRange(location: start, length: contentsEnd - start))
            } else {
                flushBlock()
            }
            index = end
        }
        flushBlock()

        return result
    }

    /// Markdown 分隔行只由 `|`、`-`、`:` 和空白组成，不产出单元格值。
    private static func isSeparatorTableRow(_ rowText: String) -> Bool {
        var inner = rowText.trimmingCharacters(in: .whitespaces)
        if inner.hasPrefix("|") { inner.removeFirst() }
        if inner.hasSuffix("|") { inner.removeLast() }
        return !inner.isEmpty && inner.allSatisfy { character in
            character.isWhitespace || character == "|" || character == "-" || character == ":"
        }
    }

    // MARK: - 正则模式

    /// 规格中的字段标签（`Key`/`关键词`/`URL`/`链接`）及其冒号后的值。
    private static let fieldLabelPattern = regex(
        "^[ \\t]*(Key|URL|关键词|链接)[ \\t]*[:：][ \\t]*(.+)$",
        options: [.anchorsMatchLines, .caseInsensitive]
    )

    private static let urlPattern = regex("https?://[^\\s]+")

    private static let emailPattern = regex("[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\\.[A-Za-z]{2,}")

    private static let phonePattern = regex(
        "(?:\\+?\\d{1,3}[\\s.-]?)?(?:\\(\\d{2,5}\\)[\\s.-]?)?\\d{3,4}[\\s.-]\\d{3,4}(?:[\\s.-]\\d{3,4})?"
    )

    /// 以 `- `、`* ` 或数字加点（如 `1. `）开头的列表项。
    private static let listItemPattern = regex(
        "^[ \\t]*(?:-|\\*|\\d+\\.)[ \\t]+(.+)$",
        options: [.anchorsMatchLines]
    )

    /// 三反引号围栏代码块；捕获块内内容作为值。
    /// 起止围栏都必须锚定在行首（允许至多 3 个前导空格，与 CommonMark 一致），
    /// 闭合围栏行只允许有空白后缀。这样行内反引号不会开/闭代码块，缩进的闭合
    /// 围栏也能正确闭合。若围栏一直未闭合，则按 CommonMark 规则把到文末的内容
    /// 都视为代码值，避免把代码块里的 URL/列表等再当作独立值提取。
    private static let codeBlockPattern = regex(
        "^[ \\t]{0,3}```[^\\n]*\\n([\\s\\S]*?)(?:^[ \\t]{0,3}```[ \\t]*$|\\z)",
        options: [.anchorsMatchLines]
    )

    /// 非空单元格：以行首或管道开头、到管道或行尾结束，剥去前后空白。
    /// 兼容“无外边框管道”的行，也兼容没有尾部管道的最后一个单元格。
    private static let tableCellPattern = regex(
        "(?:^|\\|)[ \\t]*([^|\\n]+?)[ \\t]*(?=\\||$)",
        options: [.anchorsMatchLines]
    )

    private static func regex(_ pattern: String, options: NSRegularExpression.Options = []) -> NSRegularExpression {
        // 模式在编译期即固定；失败意味着编程错误。
        try! NSRegularExpression(pattern: pattern, options: options)
    }
}

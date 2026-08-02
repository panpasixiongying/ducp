import AppKit

/// 剪贴板载荷分类。这是“非文本格式绝不改写”这一安全约束的裁决点：
/// 只有 `.textOnly` 载荷才允许替换文字表示。
enum ClipboardPayloadKind: Equatable {
    case empty
    case textOnly
    case containsNonText
}

extension ClipboardPayloadKind {
    /// 按剪贴板项目类型集合分类载荷。
    ///
    /// 只含文本表示（`.string`、`.rtf`、`.html` 及其旧式别名）的项目为 `.textOnly`；
    /// 空集合为 `.empty`；含 `.fileURL`、`.png`、`.tiff`、`.pdf`、`.rtfd`
    /// （真实 RTFD 载荷使用 `com.apple.flat-rtfd`）、图片或任何未知类型的项目为
    /// `.containsNonText`。未知类型一律按非文本处理，以保证绝不放行改写文件、图片、
    /// PDF 或应用自定义数据。
    static func classify(utis: [String]) -> ClipboardPayloadKind {
        guard !utis.isEmpty else { return .empty }
        for uti in utis {
            guard Self.textOnlyTypes.contains(uti) else { return .containsNonText }
        }
        return .textOnly
    }

    /// 改写前的 fail-closed 决策：只有载荷为 `.textOnly` 且自快照以来 changeCount
    /// 未变化时才允许改写。任何并发的剪贴板变更都会使该决策失败，从而原样保留剪贴板。
    static func canRewriteTextRepresentations(
        kind: ClipboardPayloadKind,
        snapshotChangeCount: Int,
        currentChangeCount: Int
    ) -> Bool {
        kind == .textOnly && currentChangeCount == snapshotChangeCount
    }

    /// 允许替换文字表示的类型白名单。
    ///
    /// `NSPasteboard` 为文本表示同时暴露现代 UTI 与旧式别名：写入 `.string` 时
    /// 类型表必含 `NSStringPboardType`，写入 `.rtf` 时必含 NeXT RTF 类型，富文本
    /// 复制还会带 UTF-16 与内部 `CorePasteboardFlavorType 0x75743136`（即 ASCII
    /// "ut16"）文本风味。这些全部是纯文本表示，因此都归入白名单；`.fileURL`、
    /// 图片、PDF、`.rtfd`（`com.apple.flat-rtfd`）及未知类型不在此列。
    private static let textOnlyTypes: Set<String> = [
        // 现代文本 UTI（brief 的 .string / .rtf / .html）
        NSPasteboard.PasteboardType.string.rawValue, // "public.utf8-plain-text"
        NSPasteboard.PasteboardType.rtf.rawValue,    // "public.rtf"
        NSPasteboard.PasteboardType.html.rawValue,   // "public.html"
        // NSPasteboard 为文本表示暴露的旧式别名
        "NSStringPboardType",                          // 旧式纯文本
        "NeXT Rich Text Format v1.0 pasteboard type",  // 旧式 RTF
        "Apple HTML pasteboard type",                  // 旧式 HTML
        // 其它纯文本编码表示
        "public.plain-text",
        "public.utf16-plain-text",
        "public.utf16-external-plain-text",
        "CorePasteboardFlavorType 0x75743136", // 内部 UTF-16 文本风味（"ut16"）
    ]
}

/// 纯函数：根据改写前存在的文本表示类型集合，决定改写时要重新生成哪些表示。
///
/// 现代 UTI 与其旧式别名经由同一条写入路径重新生成（例如写入 `.rtf` 数据会同时产生
/// NeXT RTF 类型与 UTF-16 文本风味；写入 `.html` 会同时产生 Apple HTML 类型）。
/// 因此任何已有的文字表示都不会被静默丢弃，旧式-only 的文本载荷不会在改写后退化为
/// 纯文本。`public.utf16-external-plain-text` 与内部 `CorePasteboardFlavorType`
/// "ut16" 在写入 `.rtf` 时已被覆盖，故仅在无 RTF 时单独重建。
struct TextRewritePlan: Equatable {
    let writeRTF: Bool
    let writeHTML: Bool
    let writeUTF16External: Bool
    let writeUTF16Plain: Bool
    let writePlainText: Bool

    static func plan(utis: [String]) -> TextRewritePlan {
        let types = Set(utis)
        let hasRTF = types.contains(NSPasteboard.PasteboardType.rtf.rawValue)
            || types.contains("NeXT Rich Text Format v1.0 pasteboard type")
        let hasHTML = types.contains(NSPasteboard.PasteboardType.html.rawValue)
            || types.contains("Apple HTML pasteboard type")
        let hasUTF16External = types.contains("public.utf16-external-plain-text")
            || types.contains("CorePasteboardFlavorType 0x75743136")
        return TextRewritePlan(
            writeRTF: hasRTF,
            writeHTML: hasHTML,
            writeUTF16External: hasUTF16External && !hasRTF,
            writeUTF16Plain: types.contains("public.utf16-plain-text"),
            writePlainText: types.contains("public.plain-text")
        )
    }
}

/// 隔离系统剪贴板访问的协议。核心逻辑只通过该协议读写剪贴板，不直接接触
/// `NSPasteboard`。
protocol ClipboardClient: AnyObject {
    var changeCount: Int { get }
    var payloadKind: ClipboardPayloadKind { get }
    var canReplaceTextRepresentations: Bool { get }
    func plainText() -> String?
    func writePlainText(_ text: String)
    @discardableResult
    func replaceTextRepresentations(with text: String) -> Bool
}

extension ClipboardClient {
    func writePlainText(_ text: String) {
        fatalError("ClipboardClient conformer must implement writePlainText(_:)")
    }
}

/// `NSPasteboard.general`（或注入的粘贴板）的只读/可替换文字适配器。
///
/// 安全不变量：只有载荷为 `.textOnly` 时才允许改写文字表示；只要存在任何非文本
/// 表示，`replaceTextRepresentations(with:)` 就什么都不做，原样保留系统剪贴板。
/// 改写前对 changeCount / 载荷分类 / 类型表做一次性快照，并在任何写入前复核
/// changeCount；若并发变更已发生，则 fail closed——返回 false 且不清空、不改写。
final class SystemPasteboardClient: ClipboardClient {
    private let pasteboard: NSPasteboard

    init(pasteboard: NSPasteboard = .general) {
        self.pasteboard = pasteboard
    }

    var changeCount: Int {
        pasteboard.changeCount
    }

    var payloadKind: ClipboardPayloadKind {
        ClipboardPayloadKind.classify(utis: (pasteboard.types ?? []).map(\.rawValue))
    }

    var canReplaceTextRepresentations: Bool {
        payloadKind == .textOnly
    }

    func plainText() -> String? {
        pasteboard.string(forType: .string)
    }

    func writePlainText(_ text: String) {
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
    }

    @discardableResult
    func replaceTextRepresentations(with text: String) -> Bool {
        // 一次性快照改写所依赖的全部状态：changeCount、载荷分类、类型表与纯文本内容。
        // 后续任何清空/改写都只在该状态未变化时进行（fail closed）。changeCount 会在
        // 任何剪贴板写入后推进，因此它也覆盖分类与文本内容的变化。
        let snapshotChangeCount = pasteboard.changeCount
        let snapshotUTIs = (pasteboard.types ?? []).map(\.rawValue)
        let snapshotKind = ClipboardPayloadKind.classify(utis: snapshotUTIs)
        let snapshotText = pasteboard.string(forType: .string)

        // 非文本载荷、空载荷或并发变更都绝不改写：调用方即便误调也保持剪贴板不变。
        guard ClipboardPayloadKind.canRewriteTextRepresentations(
            kind: snapshotKind,
            snapshotChangeCount: snapshotChangeCount,
            currentChangeCount: pasteboard.changeCount
        ) else { return false }

        // 纯文本内容自快照以来也已变化（changeCount 之外的显式防御层）。
        guard pasteboard.string(forType: .string) == snapshotText else { return false }

        let plan = TextRewritePlan.plan(utis: snapshotUTIs)

        // 复核 changeCount 之后才清空重建。clearContents 自身会推进 changeCount，
        // 因此该次校验必须发生在任何写入之前。
        pasteboard.clearContents()
        // 纯文本表示（现代 `public.utf8-plain-text` 与旧式 `NSStringPboardType`）。
        pasteboard.setString(text, forType: .string)

        if plan.writeRTF, let data = Self.rtfData(from: text) {
            // 同时重建 NeXT RTF 类型与 UTF-16 文本风味。
            pasteboard.setData(data, forType: .rtf)
        }
        if plan.writeHTML, let data = Self.htmlData(from: text) {
            // 同时重建 Apple HTML 类型。
            pasteboard.setData(data, forType: .html)
        }
        if plan.writeUTF16External, let data = Self.utf16Data(from: text) {
            pasteboard.setData(data, forType: NSPasteboard.PasteboardType("public.utf16-external-plain-text"))
        }
        if plan.writeUTF16Plain, let data = Self.utf16Data(from: text) {
            pasteboard.setData(data, forType: NSPasteboard.PasteboardType("public.utf16-plain-text"))
        }
        if plan.writePlainText {
            pasteboard.setString(text, forType: NSPasteboard.PasteboardType("public.plain-text"))
        }
        return true
    }

    private static func rtfData(from text: String) -> Data? {
        let attributed = NSAttributedString(string: text)
        return attributed.rtf(
            from: NSRange(location: 0, length: attributed.length),
            documentAttributes: [:]
        )
    }

    private static func htmlData(from text: String) -> Data? {
        let attributed = NSAttributedString(string: text)
        return try? attributed.data(
            from: NSRange(location: 0, length: attributed.length),
            documentAttributes: [.documentType: NSAttributedString.DocumentType.html]
        )
    }

    private static func utf16Data(from text: String) -> Data? {
        // UTF-16 带 BOM，与 `public.utf16-external-plain-text` / CorePasteboard "ut16"
        // 的实际编码一致（实测 NSPasteboard 写入 .rtf 时衍生的 UTF-16 表示同样以
        // 0xFF 0xFE 开头）。
        text.data(using: .utf16)
    }
}

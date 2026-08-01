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
    /// 空集合为 `.empty`；含 `.fileURL`、`.png`、`.tiff`、`.pdf`、`.rtfd` 或任何
    /// 未知类型的项目为 `.containsNonText`。未知类型一律按非文本处理，以保证绝不放行
    /// 改写文件、图片、PDF 或应用自定义数据。
    static func classify(utis: [String]) -> ClipboardPayloadKind {
        guard !utis.isEmpty else { return .empty }
        for uti in utis {
            guard Self.textOnlyTypes.contains(uti) else { return .containsNonText }
        }
        return .textOnly
    }

    /// 允许替换文字表示的类型白名单。
    ///
    /// `NSPasteboard` 为文本表示同时暴露现代 UTI 与旧式别名：写入 `.string` 时
    /// 类型表必含 `NSStringPboardType`，写入 `.rtf` 时必含 NeXT RTF 类型，富文本
    /// 复制还会带 UTF-16 与内部 `CorePasteboardFlavorType 0x75743136`（即 ASCII
    /// "ut16"）文本风味。这些全部是纯文本表示，因此都归入白名单；`.fileURL`、
    /// 图片、PDF、`.rtfd` 及未知类型不在此列。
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

/// 隔离系统剪贴板访问的协议。核心逻辑只通过该协议读写剪贴板，不直接接触
/// `NSPasteboard`。
protocol ClipboardClient: AnyObject {
    var changeCount: Int { get }
    var payloadKind: ClipboardPayloadKind { get }
    var canReplaceTextRepresentations: Bool { get }
    func plainText() -> String?
    func replaceTextRepresentations(with text: String)
}

/// `NSPasteboard.general`（或注入的粘贴板）的只读/可替换文字适配器。
///
/// 安全不变量：只有载荷为 `.textOnly` 时才允许改写文字表示；只要存在任何非文本
/// 表示，`replaceTextRepresentations(with:)` 就什么都不做，原样保留系统剪贴板。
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

    func replaceTextRepresentations(with text: String) {
        // 非文本载荷或空载荷绝不改写：调用方即便误调也保持系统剪贴板不变。
        guard canReplaceTextRepresentations else { return }

        // 记录改写前存在的文字表示集合；clearContents 会清空粘贴板。
        let textTypes = Set([NSPasteboard.PasteboardType.string, .rtf, .html])
        let presentTextTypes = (pasteboard.types ?? []).filter { textTypes.contains($0) }

        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)

        if presentTextTypes.contains(.rtf), let rtfData = Self.rtfData(from: text) {
            pasteboard.setData(rtfData, forType: .rtf)
        }
        if presentTextTypes.contains(.html), let htmlData = Self.htmlData(from: text) {
            pasteboard.setData(htmlData, forType: .html)
        }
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
}

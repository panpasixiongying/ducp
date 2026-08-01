@testable import Ducp

/// Task 4 测试替身：可编程的剪贴板。Task 5 复用同一替身驱动控制器测试。
final class FakeClipboard: ClipboardClient {
    var changeCount: Int
    var payloadKind: ClipboardPayloadKind
    var text: String?
    private(set) var replacedText: String?

    init(changeCount: Int, payloadKind: ClipboardPayloadKind, text: String?) {
        self.changeCount = changeCount
        self.payloadKind = payloadKind
        self.text = text
    }

    var canReplaceTextRepresentations: Bool { payloadKind == .textOnly }
    func plainText() -> String? { text }
    @discardableResult
    func replaceTextRepresentations(with text: String) -> Bool {
        // 与 SystemPasteboardClient 的 fail-closed 语义一致：非文本载荷绝不改写。
        guard payloadKind == .textOnly else { return false }
        replacedText = text
        self.text = text
        return true
    }
}

/// Task 4 测试替身：可编程的键盘事件发送器。
final class FakeKeyboardPoster: KeyboardEventPosting {
    var copyCount = 0
    var pasteCount = 0
    var onCopy: (() -> Void)?

    init(onCopy: (() -> Void)? = nil) { self.onCopy = onCopy }
    func postCopy() throws { copyCount += 1; onCopy?() }
    func postPaste() throws { pasteCount += 1 }
}

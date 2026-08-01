import XCTest
import AppKit
import CoreGraphics
@testable import Ducp

/// Task 4 运行时适配器测试：直接驱动 `SystemPasteboardClient` / `CGKeyboardEventPoster` /
/// `MacPermissionClient`（本地私有 `NSPasteboard`，不触碰系统剪贴板）。
final class PlatformAdapterTests: XCTestCase {
    private func makePrivatePasteboard() -> NSPasteboard {
        NSPasteboard(name: NSPasteboard.Name(rawValue: "com.ducp.test.\(UUID().uuidString)"))
    }

    // MARK: - 剪贴板改写（SystemPasteboardClient）

    func testSystemPasteboardClientRewritesTextOnlyPasteboard() {
        let pb = makePrivatePasteboard()
        let attributed = NSAttributedString(string: "original rich text")
        let rtfData = attributed.rtf(
            from: NSRange(location: 0, length: attributed.length),
            documentAttributes: [:]
        )!
        pb.clearContents()
        pb.setString("original rich text", forType: .string)
        pb.setData(rtfData, forType: .rtf)

        let client = SystemPasteboardClient(pasteboard: pb)
        XCTAssertEqual(client.payloadKind, .textOnly)

        let replaced = client.replaceTextRepresentations(with: "replacement")

        XCTAssertTrue(replaced)
        XCTAssertEqual(pb.string(forType: .string), "replacement")
        // RTF 表示被重建（现代 + 旧式 NeXT RTF 类型都在）。
        XCTAssertNotNil(pb.data(forType: .rtf))
        XCTAssertNotNil(pb.data(forType: NSPasteboard.PasteboardType("NeXT Rich Text Format v1.0 pasteboard type")))
    }

    func testSystemPasteboardClientNoOpOnNonTextPasteboard() {
        let pb = makePrivatePasteboard()
        let fileURL = URL(fileURLWithPath: "/tmp/ducp-do-not-touch.txt")
        pb.clearContents()
        pb.setString("URL: https://example.com", forType: .string)
        pb.setData(fileURL.absoluteString.data(using: .utf8)!, forType: .fileURL)

        let beforeTypes = (pb.types ?? []).map(\.rawValue).sorted()
        let beforeString = pb.string(forType: .string)
        let beforeFileData = pb.data(forType: .fileURL)

        let client = SystemPasteboardClient(pasteboard: pb)
        XCTAssertEqual(client.payloadKind, .containsNonText)

        let replaced = client.replaceTextRepresentations(with: "ducp")

        // 非文本载荷绝不改写：返回 false，内容逐字节保持不变。
        XCTAssertFalse(replaced)
        XCTAssertEqual(pb.string(forType: .string), beforeString)
        XCTAssertEqual(pb.data(forType: .fileURL), beforeFileData)
        XCTAssertEqual((pb.types ?? []).map(\.rawValue).sorted(), beforeTypes)
    }

    func testSystemPasteboardClientPreservesLegacyOnlyRTF() {
        // 只含旧式 NeXT RTF 类型的载荷：改写后 RTF 不得退化为纯文本。
        let pb = makePrivatePasteboard()
        let attributed = NSAttributedString(string: "original", attributes: [.font: NSFont.boldSystemFont(ofSize: 14)])
        let rtfData = attributed.rtf(
            from: NSRange(location: 0, length: attributed.length),
            documentAttributes: [:]
        )!
        pb.clearContents()
        pb.setData(rtfData, forType: NSPasteboard.PasteboardType("NeXT Rich Text Format v1.0 pasteboard type"))

        XCTAssertEqual(ClipboardPayloadKind.classify(utis: (pb.types ?? []).map(\.rawValue)), .textOnly)

        let client = SystemPasteboardClient(pasteboard: pb)
        let replaced = client.replaceTextRepresentations(with: "replacement")

        XCTAssertTrue(replaced)
        XCTAssertEqual(pb.string(forType: .string), "replacement")
        // RTF 表示仍然存在（旧式 NeXT RTF 与派生出的现代 public.rtf）。
        XCTAssertNotNil(pb.data(forType: NSPasteboard.PasteboardType("NeXT Rich Text Format v1.0 pasteboard type")))
        XCTAssertNotNil(pb.data(forType: .rtf))
    }

    func testSystemPasteboardClientReturnFalseForEmptyPasteboard() {
        let pb = makePrivatePasteboard()
        pb.clearContents()

        let client = SystemPasteboardClient(pasteboard: pb)
        XCTAssertEqual(client.payloadKind, .empty)

        let replaced = client.replaceTextRepresentations(with: "ducp")
        XCTAssertFalse(replaced)
        XCTAssertNil(pb.string(forType: .string))
    }

    // MARK: - 键盘事件标记（CGKeyboardEventPoster）

    func testGeneratedEventTagValue() {
        XCTAssertEqual(CGKeyboardEventPoster.generatedEventTag, 0x64756370)
    }

    func testMarkGeneratedAppliesTagAndCommandFlag() throws {
        // 创建事件但不发送：验证每个合成事件都带固定私有标记与 Cmd 修饰键。
        let event = try XCTUnwrap(
            CGEvent(keyboardEventSource: nil, virtualKey: 8, keyDown: true)
        )
        let marked = CGKeyboardEventPoster.markGenerated(event)

        XCTAssertEqual(marked.getIntegerValueField(.eventSourceUserData), CGKeyboardEventPoster.generatedEventTag)
        XCTAssertTrue(marked.flags.contains(.maskCommand))
    }

    // MARK: - 权限客户端（MacPermissionClient）

    func testPrivacySettingsURLSelectsAccessibilityWhenNotGranted() {
        let url = MacPermissionClient.privacySettingsURL(accessibilityGranted: false)
        XCTAssertTrue(url.absoluteString.contains("Privacy_Accessibility"))
    }

    func testPrivacySettingsURLSelectsInputMonitoringWhenGranted() {
        let url = MacPermissionClient.privacySettingsURL(accessibilityGranted: true)
        XCTAssertTrue(url.absoluteString.contains("Privacy_ListenEvent"))
    }

    func testInputProbeEventMaskListensForKeyDown() {
        let expected = CGEventMask(1 << CGEventType.keyDown.rawValue)
        XCTAssertEqual(MacPermissionClient.inputProbeEventMask, expected)
        XCTAssertNotEqual(MacPermissionClient.inputProbeEventMask, 0)
    }
}

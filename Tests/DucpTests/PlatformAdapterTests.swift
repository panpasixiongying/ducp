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

    private func runningApplication(
        isTerminated: Bool = false,
        processIdentifier: Int32 = 42,
        activationPolicy: ForegroundApplicationActivationPolicy = .regular,
        bundleIdentifier: String? = "com.example.Editor"
    ) -> RunningApplicationSnapshot {
        RunningApplicationSnapshot(
            isTerminated: isTerminated,
            processIdentifier: processIdentifier,
            activationPolicy: activationPolicy,
            bundleIdentifier: bundleIdentifier
        )
    }

    // MARK: - 前台应用安全分类

    func testForegroundApplicationMapperAcceptsLiveRegularApplication() {
        XCTAssertEqual(
            ForegroundApplicationState.map(runningApplication()),
            .verifiedUserApplication
        )
    }

    func testForegroundApplicationMapperRejectsAccessoryAndProhibitedApplications() {
        for policy in [ForegroundApplicationActivationPolicy.accessory, .prohibited] {
            XCTAssertEqual(
                ForegroundApplicationState.map(runningApplication(activationPolicy: policy)),
                .unavailable,
                "Unexpected state for activation policy: \(policy)"
            )
        }
    }

    func testForegroundApplicationMapperRejectsTerminatedApplications() {
        XCTAssertEqual(
            ForegroundApplicationState.map(runningApplication(isTerminated: true)),
            .unavailable
        )
    }

    func testForegroundApplicationMapperRejectsNonpositiveProcessIdentifiers() {
        for processIdentifier in [Int32(0), Int32(-1)] {
            XCTAssertEqual(
                ForegroundApplicationState.map(runningApplication(processIdentifier: processIdentifier)),
                .unavailable,
                "Unexpected state for process identifier: \(processIdentifier)"
            )
        }
    }

    func testForegroundApplicationMapperRejectsNilAndEmptyBundleIdentifiers() {
        let bundleIdentifiers: [String?] = [nil, ""]
        for bundleIdentifier in bundleIdentifiers {
            XCTAssertEqual(
                ForegroundApplicationState.map(runningApplication(bundleIdentifier: bundleIdentifier)),
                .unavailable,
                "Unexpected state for bundle identifier: \(String(describing: bundleIdentifier))"
            )
        }
    }

    func testForegroundApplicationMapperClassifiesLoginWindow() {
        XCTAssertEqual(
            ForegroundApplicationState.map(
                runningApplication(bundleIdentifier: "com.apple.loginwindow")
            ),
            .loginWindow
        )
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

    func testSystemPasteboardClientNoOpOnRTFDPayload() throws {
        // 真实 RTFD：带附件的富文本。复制这类内容时 NSPasteboard 暴露实际 UTI
        // "com.apple.flat-rtfd"（flat RTFD），它不是文本表示，绝不允许改写。
        let pb = makePrivatePasteboard()
        let attachment = NSTextAttachment(data: Data("attachment".utf8), ofType: "public.data")
        let attributed = NSAttributedString(string: "original", attributes: [.attachment: attachment])
        let rtfdData = try XCTUnwrap(
            attributed.rtfd(
                from: NSRange(location: 0, length: attributed.length),
                documentAttributes: [:]
            )
        )
        let rtfdType = NSPasteboard.PasteboardType("com.apple.flat-rtfd")
        pb.clearContents()
        pb.setData(rtfdData, forType: rtfdType)

        let beforeTypes = (pb.types ?? []).map(\.rawValue).sorted()
        let beforeRTFDData = pb.data(forType: rtfdType)

        let client = SystemPasteboardClient(pasteboard: pb)
        XCTAssertEqual(client.payloadKind, .containsNonText)

        let replaced = client.replaceTextRepresentations(with: "ducp")

        // RTFD 载荷绝不改写：返回 false，RTFD 数据与类型表逐字节保持不变。
        XCTAssertFalse(replaced)
        XCTAssertEqual(pb.data(forType: rtfdType), beforeRTFDData)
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

    func testOpeningPrivacySettingsRequestsOnlyMissingAccessibilityPermission() {
        var accessibilityPromptCount = 0
        var inputMonitoringPromptCount = 0
        var openedURL: URL?
        let client = MacPermissionClient(
            accessibilityCheck: { false },
            inputMonitoringCheck: { true },
            requestAccessibilityAccess: { accessibilityPromptCount += 1 },
            requestInputMonitoringAccess: { inputMonitoringPromptCount += 1 },
            openSettings: { openedURL = $0 }
        )

        client.openPrivacySettings()

        XCTAssertEqual(accessibilityPromptCount, 1)
        XCTAssertEqual(inputMonitoringPromptCount, 0)
        XCTAssertTrue(try XCTUnwrap(openedURL).absoluteString.contains("Privacy_Accessibility"))
    }

    func testOpeningPrivacySettingsRequestsOnlyMissingInputMonitoringPermission() {
        var accessibilityPromptCount = 0
        var inputMonitoringPromptCount = 0
        var openedURL: URL?
        let client = MacPermissionClient(
            accessibilityCheck: { true },
            inputMonitoringCheck: { false },
            requestAccessibilityAccess: { accessibilityPromptCount += 1 },
            requestInputMonitoringAccess: { inputMonitoringPromptCount += 1 },
            openSettings: { openedURL = $0 }
        )

        client.openPrivacySettings()

        XCTAssertEqual(accessibilityPromptCount, 0)
        XCTAssertEqual(inputMonitoringPromptCount, 1)
        XCTAssertTrue(try XCTUnwrap(openedURL).absoluteString.contains("Privacy_ListenEvent"))
    }

    func testInputModifiersMapsCGEventFlagsInEventMonitorAdapter() {
        let flags: CGEventFlags = [.maskShift, .maskCommand, .maskAlternate]
        let modifiers = InputModifiers(cgEventFlags: flags)

        XCTAssertTrue(modifiers.contains(.shift))
        XCTAssertTrue(modifiers.contains(.command))
        XCTAssertTrue(modifiers.contains(.option))
        XCTAssertFalse(modifiers.contains(.control))
    }

    func testSecureFocusClassificationFailsClosedForTrustAndAXFailures() {
        XCTAssertEqual(
            MacSecureInputClient.classifySecureFocus(isProcessTrusted: false, focusedSubrole: nil),
            .unknown
        )
        XCTAssertEqual(
            MacSecureInputClient.classifySecureFocus(isProcessTrusted: true, focusedSubrole: nil),
            .unknown
        )
        XCTAssertEqual(
            MacSecureInputClient.classifySecureFocus(isProcessTrusted: true, focusedSubrole: "AXTextField"),
            .notSecure
        )
        XCTAssertEqual(
            MacSecureInputClient.classifySecureFocus(isProcessTrusted: true, focusedSubrole: "AXSecureTextField"),
            .secure
        )
    }
}

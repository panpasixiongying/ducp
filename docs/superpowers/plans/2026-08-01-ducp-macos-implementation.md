# ducp macOS 实施计划

> **供代理执行：** 必须使用 `superpowers:subagent-driven-development`（推荐）或 `superpowers:executing-plans` 逐任务实施。所有步骤使用复选框记录进度。

**目标：** 构建一个 macOS 14+ 原生 Swift 菜单栏工具，在本机自动复制用户的选中内容，并用可配置的双击手势粘贴到当前焦点应用。

**架构：** 以 Swift Package 管理可测试的应用源码。纯 Swift 核心负责设置、状态机、关键内容规则及编排；AppKit/ApplicationServices 适配器隔离系统剪贴板、权限和全局输入事件；SwiftUI 只负责菜单栏和设置展示。事件监听使用带私有标记的 `CGEvent`，防止合成的复制、粘贴事件再次触发自身。

**技术栈：** Swift 6.3、SwiftUI、AppKit、ApplicationServices、Foundation、XCTest、Swift Package Manager。

## 全局约束

- 目标为 macOS 14 及以上；不使用 AI、网络、遥测、剪贴板历史或内容持久化。
- 所有复制、粘贴都必须通过来源或目标应用的标准 `Cmd+C`、`Cmd+V` 处理路径。
- 只有文本剪贴板项目允许执行关键内容规则；包含文件、图片、PDF、富文本附件或未知类型时必须完整保留原始格式。
- 关键内容写回记录 `NSPasteboard.changeCount`，并在清空前立即复核以失败关闭；macOS 不提供原子条件写入，故第一版接受最后检查与写入之间不可消除的极小跨进程竞争窗口。
- 只有“辅助功能”和“输入监控”权限都已授予时，才允许安装事件监听和生成键盘事件。
- macOS 安全输入、可识别的密码文本框、登录窗口和锁屏界面必须禁用监听、复制和粘贴。
- 每个系统 API 必须位于可替换的协议后；核心逻辑不得直接读取 `NSPasteboard` 或 `CGEvent`。
- 实施工作在 `feature/ducp-macos` 隔离分支中进行；每个已完成任务必须以独立 Git 提交落盘。
- 开发环境已选中完整 Xcode 26.6。`swift test` 和 `swift build` 可以验证包源码；构建、签名 `.app` 以及授权手工验收仍需按 Task 8 完成。

---

## 文件结构

| 路径 | 责任 |
| --- | --- |
| `Package.swift` | 定义 macOS 14 的可执行 `Ducp` 目标及 `DucpTests` 测试目标。 |
| `Sources/Ducp/App/DucpApp.swift` | SwiftUI 应用入口、`MenuBarExtra` 和设置场景。 |
| `Sources/Ducp/App/AppDelegate.swift` | 配置 accessory 激活策略，装配 `DucpCoordinator`。 |
| `Sources/Ducp/App/MenuBarContentView.swift` | 菜单栏状态、启用开关和设置绑定。 |
| `Sources/Ducp/App/SettingsView.swift` | 触发方式、粘贴动作、文本策略和权限状态设置界面。 |
| `Sources/Ducp/Core/DucpSettings.swift` | 设置枚举、不可变设置值和 `UserDefaults` 存储。 |
| `Sources/Ducp/Core/InteractionState.swift` | 自动复制、双击、确认粘贴的纯状态机。 |
| `Sources/Ducp/Core/KeyContentExtractor.swift` | 无网络、确定性文字关键值提取器。 |
| `Sources/Ducp/Core/InputEvent.swift` | 与 `CGEvent` 无关的鼠标、修饰键和处理结果模型。 |
| `Sources/Ducp/Core/GestureClassifier.swift` | 根据设置和状态判定复制候选及是否拦截双击第二次点击。 |
| `Sources/Ducp/Platform/PermissionClient.swift` | 权限查询与系统设置跳转协议及 macOS 实现。 |
| `Sources/Ducp/Platform/PasteboardClient.swift` | 剪贴板分类、读取、替换文字表示的协议及 `NSPasteboard` 实现。 |
| `Sources/Ducp/Platform/KeyboardEventPoster.swift` | 发送带标记 `Cmd+C`、`Cmd+V` 的协议及 `CGEvent` 实现。 |
| `Sources/Ducp/Platform/GlobalInputMonitor.swift` | 输入监听协议及 `CGEventTap` 实现。 |
| `Sources/Ducp/Platform/SecureInputClient.swift` | 安全输入和安全焦点元素检测协议及 macOS 实现。 |
| `Sources/Ducp/Features/SelectionCopyController.swift` | 复制防抖、`changeCount` 成功判定和文本策略应用。 |
| `Sources/Ducp/Features/PasteController.swift` | 立即或确认粘贴请求编排。 |
| `Sources/Ducp/Features/DucpCoordinator.swift` | 装配服务、响应输入事件、启停监听和显示状态。 |
| `Tests/DucpTests/*.swift` | 与上述核心及编排文件一一对应的 XCTest。 |

## Task 1: 建立 Swift 包与设置领域模型

**文件：**
- 创建：`Package.swift`
- 创建：`Sources/Ducp/Core/DucpSettings.swift`
- 创建：`Sources/Ducp/App/DucpApp.swift`
- 创建：`Sources/Ducp/App/AppDelegate.swift`
- 创建：`Tests/DucpTests/DucpSettingsTests.swift`

**接口：**
- 产出 `PasteTrigger`、`PasteAction`、`TextStrategy`、`DucpSettings` 和 `SettingsStore`，供后续所有控制器读取。
- `SettingsStore` 必须公开 `var settings: DucpSettings { get set }`。

- [x] **步骤 1：编写默认值和持久化失败测试**

```swift
import XCTest
@testable import Ducp

final class DucpSettingsTests: XCTestCase {
    func testDefaultsUseSafeKeyContentAndNextDoubleClick() {
        let store = SettingsStore(defaults: UserDefaults(suiteName: UUID().uuidString)!)

        XCTAssertEqual(store.settings, DucpSettings(
            isEnabled: false,
            pasteTrigger: .nextDoubleClick,
            pasteAction: .immediate,
            textStrategy: .keyContent
        ))
    }

    func testWritesAndReadsEverySetting() {
        let defaults = UserDefaults(suiteName: UUID().uuidString)!
        let store = SettingsStore(defaults: defaults)
        store.settings = DucpSettings(
            isEnabled: true,
            pasteTrigger: .shiftDoubleClick,
            pasteAction: .confirm,
            textStrategy: .entireSelection
        )

        XCTAssertEqual(SettingsStore(defaults: defaults).settings, store.settings)
    }
}
```

- [x] **步骤 2：运行测试并确认失败**

运行：`swift test --filter DucpSettingsTests`

预期：失败，提示无法导入 `Ducp` 或找不到 `SettingsStore`。

- [x] **步骤 3：创建包和最小设置实现**

```swift
// Sources/Ducp/Core/DucpSettings.swift
enum PasteTrigger: String, CaseIterable, Codable { case nextDoubleClick, shiftDoubleClick }
enum PasteAction: String, CaseIterable, Codable { case immediate, confirm }
enum TextStrategy: String, CaseIterable, Codable { case keyContent, entireSelection }

struct DucpSettings: Equatable, Codable {
    var isEnabled: Bool
    var pasteTrigger: PasteTrigger
    var pasteAction: PasteAction
    var textStrategy: TextStrategy
}

final class SettingsStore {
    private enum Key {
        static let isEnabled = "ducp.isEnabled"
        static let pasteTrigger = "ducp.pasteTrigger"
        static let pasteAction = "ducp.pasteAction"
        static let textStrategy = "ducp.textStrategy"
    }

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    var settings: DucpSettings {
        get {
            DucpSettings(
                isEnabled: defaults.object(forKey: Key.isEnabled) as? Bool ?? false,
                pasteTrigger: PasteTrigger(rawValue: defaults.string(forKey: Key.pasteTrigger) ?? "") ?? .nextDoubleClick,
                pasteAction: PasteAction(rawValue: defaults.string(forKey: Key.pasteAction) ?? "") ?? .immediate,
                textStrategy: TextStrategy(rawValue: defaults.string(forKey: Key.textStrategy) ?? "") ?? .keyContent
            )
        }
        set {
            defaults.set(newValue.isEnabled, forKey: Key.isEnabled)
            defaults.set(newValue.pasteTrigger.rawValue, forKey: Key.pasteTrigger)
            defaults.set(newValue.pasteAction.rawValue, forKey: Key.pasteAction)
            defaults.set(newValue.textStrategy.rawValue, forKey: Key.textStrategy)
        }
    }
}
```

```swift
// Package.swift
// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "ducp",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "Ducp"),
        .testTarget(name: "DucpTests", dependencies: ["Ducp"])
    ]
)

// Sources/Ducp/App/DucpApp.swift
import SwiftUI

@main
struct DucpApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        Settings { EmptyView() }
    }
}

// Sources/Ducp/App/AppDelegate.swift
import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
    }
}
```

Task 1 不启动事件监听；它只确保最小 SwiftUI 应用、设置模型和测试目标可被编译。

- [x] **步骤 4：运行设置测试和包构建**

运行：`swift test --filter DucpSettingsTests && swift build`

预期：两条命令成功；默认值和往返存储断言通过。

## Task 2: 实现可测试的交互状态机

**文件：**
- 创建：`Sources/Ducp/Core/InteractionState.swift`
- 创建：`Tests/DucpTests/InteractionStateTests.swift`

**接口：**
- 消费：`PasteTrigger`、`PasteAction`。
- 产出 `InteractionState`、`PasteRequest` 和 `PasteDecision`，供 `GestureClassifier` 与 `PasteController` 使用。

- [x] **步骤 1：编写复制超时和确认状态测试**

```swift
func testCopyArmsNextDoubleClickForSixtySeconds() {
    var state = InteractionState.idle
    let copiedAt = Date(timeIntervalSince1970: 100)
    state.recordSuccessfulCopy(at: copiedAt)

    XCTAssertEqual(state.decisionForDoubleClick(
        trigger: .nextDoubleClick,
        at: copiedAt.addingTimeInterval(59)
    ), .paste)
    XCTAssertEqual(state.decisionForDoubleClick(
        trigger: .nextDoubleClick,
        at: copiedAt.addingTimeInterval(60)
    ), .ignore)
}

func testConfirmationBlocksNewCopyCandidatesUntilResolved() {
    var state = InteractionState.idle
    state.beginConfirmation()

    XCTAssertTrue(state.suspendsCopyMonitoring)
    state.resolveConfirmation(paste: false)
    XCTAssertFalse(state.suspendsCopyMonitoring)
}
```

- [x] **步骤 2：运行测试并确认失败**

运行：`swift test --filter InteractionStateTests`

预期：失败，提示缺少 `InteractionState`。

- [x] **步骤 3：实现显式状态和转换**

```swift
enum PasteDecision: Equatable { case paste, ignore }
enum InteractionState: Equatable {
    case idle
    case copiedAwaitingPaste(expiresAt: Date)
    case awaitingConfirmation

    mutating func recordSuccessfulCopy(at date: Date)
    mutating func decisionForDoubleClick(trigger: PasteTrigger, at date: Date) -> PasteDecision
    mutating func beginConfirmation()
    mutating func resolveConfirmation(paste: Bool)
    var suspendsCopyMonitoring: Bool { get }
}
```

`recordSuccessfulCopy` 必须设置 `date + 60` 秒的失效时间。`nextDoubleClick` 只在未过期的 `copiedAwaitingPaste` 状态返回 `.paste`，并立刻回到 `.idle`；`shiftDoubleClick` 始终返回 `.paste`，但 `.awaitingConfirmation` 期间返回 `.ignore`。

- [x] **步骤 4：运行状态机测试**

运行：`swift test --filter InteractionStateTests`

预期：通过；测试同时覆盖过期和确认取消后回到空闲状态。

## Task 3: 实现本地关键内容提取规则

**文件：**
- 创建：`Sources/Ducp/Core/KeyContentExtractor.swift`
- 创建：`Tests/DucpTests/KeyContentExtractorTests.swift`

**接口：**
- 消费：`TextStrategy`。
- 产出 `KeyContentExtractor.resolvedText(from:strategy:) -> String`，供 `SelectionCopyController` 在确认文本剪贴板后调用。

- [x] **步骤 1：编写规则矩阵测试**

```swift
func testShortSelectionIsPreserved() {
    XCTAssertEqual(
        KeyContentExtractor().resolvedText(from: "只复制这里", strategy: .keyContent),
        "只复制这里"
    )
}

func testLongSelectionExtractsExplicitValuesInSourceOrder() {
    let text = """
    说明文字足够长以超过一百二十个非空白字符，且不应被当成关键内容。\n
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
```

另加测试覆盖 `entireSelection`、电子邮箱、电话、围栏代码、列表项、表格单元格、多个值去重但保持来源顺序，以及 120 个非空白字符的边界。

- [x] **步骤 2：运行测试并确认失败**

运行：`swift test --filter KeyContentExtractorTests`

预期：失败，提示缺少 `KeyContentExtractor`。

- [x] **步骤 3：用 Foundation 正则实现确定性提取器**

```swift
struct KeyContentExtractor {
    func resolvedText(from text: String, strategy: TextStrategy) -> String {
        guard strategy == .keyContent, nonWhitespaceCount(in: text) > 120,
              !isSingleLine(text) else { return text }
        let matches = explicitMatches(in: text)
        return matches.isEmpty ? text : matches.joined(separator: "\n")
    }
}
```

使用 `NSRegularExpression`，而不是云服务或语言模型。模式必须只识别规格中的字段标签、URL、邮箱、电话、三反引号代码块、以 `- `、`* ` 或数字加点开头的列表项，以及 Markdown 表格行中的非空单元格。按原字符串位置排序，精确重复值只保留第一次。

- [x] **步骤 4：运行提取器测试**

运行：`swift test --filter KeyContentExtractorTests`

预期：通过；无匹配的长文本保持字节内容不变。

## Task 4: 隔离权限、剪贴板与键盘事件系统 API

**文件：**
- 创建：`Sources/Ducp/Platform/PermissionClient.swift`
- 创建：`Sources/Ducp/Platform/PasteboardClient.swift`
- 创建：`Sources/Ducp/Platform/KeyboardEventPoster.swift`
- 创建：`Tests/DucpTests/PasteboardClassificationTests.swift`
- 创建：`Tests/DucpTests/TestDoubles.swift`

**接口：**
- 产出 `PermissionClient`、`ClipboardClient`、`KeyboardEventPosting` 和可供控制器注入的测试替身。
- `ClipboardClient` 必须公开 `changeCount`、`payloadKind`、`plainText()` 和 `replaceTextRepresentations(with:)`。

- [x] **步骤 1：编写剪贴板分类与非文本保护测试**

```swift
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
```

- [x] **步骤 2：运行测试并确认失败**

运行：`swift test --filter PasteboardClassificationTests`

预期：失败，提示缺少 `FakeClipboard` 或 `ClipboardPayloadKind`。

- [x] **步骤 3：定义协议并实现 macOS 适配器**

```swift
enum ClipboardPayloadKind: Equatable { case empty, textOnly, containsNonText }

protocol ClipboardClient: AnyObject {
    var changeCount: Int { get }
    var payloadKind: ClipboardPayloadKind { get }
    var canReplaceTextRepresentations: Bool { get }
    func plainText() -> String?
    func replaceTextRepresentations(with text: String)
}

protocol KeyboardEventPosting {
    func postCopy() throws
    func postPaste() throws
}

protocol PermissionClient {
    var accessibilityGranted: Bool { get }
    var inputMonitoringGranted: Bool { get }
    func openPrivacySettings()
}
```

`SystemPasteboardClient` 通过 `NSPasteboard.general` 分类项目：只含 `.string`、`.rtf`、`.html` 的项目为 `.textOnly`；含 `.fileURL`、`.png`、`.tiff`、`.pdf`、`.rtfd` 或任何未知 UTI 的项目为 `.containsNonText`。`CGKeyboardEventPoster` 用固定私有 `Int64` 标记所有 `Cmd+C`、`Cmd+V` 的按下和抬起事件。`MacPermissionClient` 使用辅助功能信任检查并提供隐私设置链接；输入监控状态使用最小事件监听探测，而不伪造“已授权”。

`TestDoubles.swift` 在本任务至少定义以下替身，供 Task 5 直接复用：

```swift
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
    func replaceTextRepresentations(with text: String) { replacedText = text; self.text = text }
}

final class FakeKeyboardPoster: KeyboardEventPosting {
    var copyCount = 0
    var pasteCount = 0
    var onCopy: (() -> Void)?

    init(onCopy: (() -> Void)? = nil) { self.onCopy = onCopy }
    func postCopy() throws { copyCount += 1; onCopy?() }
    func postPaste() throws { pasteCount += 1 }
}
```

- [x] **步骤 4：运行平台边界测试**

运行：`swift test --filter PasteboardClassificationTests`

预期：通过；任何包含非文本表示的测试替身均不会被允许写回文字。

### Task 4 报告（P2 补充：RTFD 回归覆盖）

- [x] **P2 测试-only 修复**：在 `PlatformAdapterTests` 新增一个真实运行时 XCTest
  `testSystemPasteboardClientNoOpOnRTFDPayload`，不修改任何生产代码。
- **场景**：用私有 `NSPasteboard`（`com.ducp.test.*`）写入真实 RTFD 载荷——由带
  `NSTextAttachment` 附件的富文本通过 `NSAttributedString.rtfd(from:)` 序列化而来，
  并以实际 UTI `com.apple.flat-rtfd` 写入类型表；随后调用
  `SystemPasteboardClient.replaceTextRepresentations(with:)`。
- **断言**：载荷分类为 `.containsNonText`；返回 `false`；RTFD 数据逐字节不变；类型表
  完全不变。
- **严格 TDD 结果**：单独运行该测试即立即通过（GREEN）——既有生产实现已正确将
  `com.apple.flat-rtfd`（非文本表示）挡在改写白名单之外并原样保留剪贴板，故记录为
  **回归覆盖测试**，未改动生产逻辑。
- **全量回归**：`swift test` 全部 76 个测试通过（含新测试，此前 75 个）。

## Task 5: 实现复制与粘贴控制器

**文件：**
- 创建：`Sources/Ducp/Features/SelectionCopyController.swift`
- 创建：`Sources/Ducp/Features/PasteController.swift`
- 创建：`Tests/DucpTests/SelectionCopyControllerTests.swift`
- 创建：`Tests/DucpTests/PasteControllerTests.swift`

**接口：**
- 消费：`ClipboardClient`、`KeyboardEventPosting`、`KeyContentExtractor`、`DucpSettings`、`InteractionState`。
- 产出 `CopyResult`、`PasteResult`、`SelectionCopying`、`Pasting` 和 `requestPaste(action:)`，供协调器通过协议调用。

- [x] **步骤 1：编写复制成功、复制失败和粘贴测试**

```swift
func testCopyArmsStateOnlyWhenChangeCountChanges() async {
    let text = String(repeating: "这是不会被提取的说明文字。", count: 12) + "\nKey: ducp"
    let clipboard = FakeClipboard(changeCount: 4, payloadKind: .textOnly, text: text)
    let poster = FakeKeyboardPoster { clipboard.changeCount = 5 }
    let controller = SelectionCopyController(clipboard: clipboard, poster: poster, extractor: .init())

    let result = await controller.copySelection(strategy: .keyContent)

    XCTAssertEqual(result, .copied)
    XCTAssertEqual(clipboard.replacedText, "ducp")
}

func testUnchangedClipboardDoesNotReportCopySuccess() async {
    let controller = SelectionCopyController(
        clipboard: FakeClipboard(changeCount: 4, payloadKind: .empty, text: nil),
        poster: FakeKeyboardPoster(),
        extractor: .init()
    )

    let result = await controller.copySelection(strategy: .keyContent)
    XCTAssertEqual(result, .notCopied)
}

func testNonTextClipboardIsNotRewrittenAfterCopy() async {
    let clipboard = FakeClipboard(changeCount: 1, payloadKind: .containsNonText, text: "Key: ducp")
    let poster = FakeKeyboardPoster { clipboard.changeCount = 2 }
    let controller = SelectionCopyController(clipboard: clipboard, poster: poster, extractor: .init())

    let result = await controller.copySelection(strategy: .keyContent)
    XCTAssertEqual(result, .copied)
    XCTAssertNil(clipboard.replacedText)
}

func testImmediatePastePostsExactlyOnePasteEvent() throws {
    let poster = FakeKeyboardPoster()
    let result = try PasteController(poster: poster).requestPaste(action: .immediate)

    XCTAssertEqual(result, .posted)
    XCTAssertEqual(poster.pasteCount, 1)
}
```

- [x] **步骤 2：运行测试并确认失败**

运行：`swift test --filter SelectionCopyControllerTests && swift test --filter PasteControllerTests`

预期：失败，提示缺少两个控制器。

- [x] **步骤 3：实现控制器**

```swift
enum CopyResult: Equatable { case copied, notCopied, unavailable }
enum PasteResult: Equatable { case posted, needsConfirmation, unavailable }

protocol SelectionCopying {
    func copySelection(strategy: TextStrategy) async -> CopyResult
}

protocol Pasting {
    func requestPaste(action: PasteAction) throws -> PasteResult
    func confirmPaste() throws -> PasteResult
    func cancelPaste()
}

final class SelectionCopyController: SelectionCopying {
    func copySelection(strategy: TextStrategy) async -> CopyResult
}

final class PasteController: Pasting {
    func requestPaste(action: PasteAction) throws -> PasteResult
    func confirmPaste() throws -> PasteResult
    func cancelPaste()
}
```

`copySelection` 在发送复制前记录 `changeCount`，调用 `postCopy()` 后轮询最多 500ms，每 25ms 检查一次。计数未变返回 `.notCopied`；计数变化后，仅在 `.textOnly` 且提取结果不同于原文时调用 `replaceTextRepresentations(with:)`。`requestPaste(action: .confirm)` 只返回 `.needsConfirmation`，不发送事件；`confirmPaste()` 才发送一次粘贴。

- [x] **步骤 4：运行控制器测试**

运行：`swift test --filter SelectionCopyControllerTests && swift test --filter PasteControllerTests`

预期：通过；未复制、非文本和取消确认不会生成额外键盘事件。

## Task 6: 实现输入事件模型、手势判定和事件监听

**文件：**
- 创建：`Sources/Ducp/Core/InputEvent.swift`
- 创建：`Sources/Ducp/Core/GestureClassifier.swift`
- 创建：`Sources/Ducp/Platform/GlobalInputMonitor.swift`
- 创建：`Sources/Ducp/Platform/SecureInputClient.swift`
- 创建：`Tests/DucpTests/GestureClassifierTests.swift`

**接口：**
- 消费：`DucpSettings`、`InteractionState`、`PasteDecision`。
- 产出 `InputDisposition`、`GestureOutcome` 和 `GestureResult`，供 `DucpCoordinator` 决定复制、显示确认或发送粘贴。

- [x] **步骤 1：编写双击和拦截测试**

```swift
func testNextDoubleClickSwallowsOnlySecondClickWhenCopyIsArmed() {
    var classifier = GestureClassifier(doubleClickInterval: 0.5)
    var state = InteractionState.copiedAwaitingPaste(expiresAt: Date(timeIntervalSince1970: 100))

    XCTAssertEqual(
        classifier.handle(.primaryMouseUp(at: 40), settings: settings(.nextDoubleClick), state: &state),
        .pass
    )
    XCTAssertEqual(
        classifier.handle(.primaryMouseUp(at: 40.2), settings: settings(.nextDoubleClick), state: &state),
        .suppressAndPaste
    )
}

func testShiftDoubleClickRequiresShiftModifier() {
    var classifier = GestureClassifier(doubleClickInterval: 0.5)
    var state = InteractionState.idle

    XCTAssertEqual(classifier.handle(.primaryMouseUp(at: 1), settings: settings(.shiftDoubleClick), state: &state), .pass)
    XCTAssertEqual(classifier.handle(.primaryMouseUp(at: 1.2), settings: settings(.shiftDoubleClick), state: &state), .pass)
}
```

另加测试覆盖带 `Shift` 的双击、60 秒过期、合成事件标签、拖动结束的复制候选和确认期间暂停复制候选。

- [x] **步骤 2：运行测试并确认失败**

运行：`swift test --filter GestureClassifierTests`

预期：失败，提示缺少 `GestureClassifier`。

- [x] **步骤 3：实现纯手势判定和 macOS 事件适配器**

```swift
enum InputDisposition: Equatable { case pass, suppress }
enum GestureOutcome: Equatable { case none, copyCandidate, paste, showConfirmation }
struct GestureResult: Equatable {
    let disposition: InputDisposition
    let outcome: GestureOutcome

    static let pass = GestureResult(disposition: .pass, outcome: .none)
    static let suppressAndPaste = GestureResult(disposition: .suppress, outcome: .paste)
}

protocol GlobalInputMonitoring: AnyObject {
    func start(_ handler: @escaping (InputEvent) -> InputDisposition) throws
    func stop()
}

struct GestureClassifier {
    mutating func handle(
        _ event: InputEvent,
        settings: DucpSettings,
        state: inout InteractionState
    ) -> GestureResult
}
```

`CGEventTapInputMonitor` 在 `.cgSessionEventTap` 安装监听，检查事件的私有标记，转换普通鼠标事件为 `InputEvent`，并根据协调器返回的 `GestureResult.disposition` 原样放行或吞掉事件。协调器使用同一结果的 `outcome` 调用复制、确认或粘贴控制器。监听被系统禁用时，只重启一次并通知协调器。`MacSecureInputClient` 调用 `IsSecureEventInputEnabled()`；触发复制候选前，还查询可访问性焦点元素是否为安全文本框。安全状态下事件必须放行，且不得交给控制器。

- [x] **步骤 4：运行手势判定测试**

运行：`swift test --filter GestureClassifierTests`

预期：通过；普通双击不被吞掉，只有符合所选模式的第二次点击被抑制。

### Task 6 报告

- **严格 TDD**：先写 `GestureClassifierTests.swift`（20 个测试），运行确认因缺少
  `GestureClassifier` / `InputEvent` 等类型而编译失败（RED）；随后实现核心与平台
  适配器，`swift test --filter GestureClassifierTests` 全绿（GREEN）。
- **交付文件**：`Sources/Ducp/Core/InputEvent.swift`（纯输入模型 + `InputModifiers`
  OptionSet，与 `CGEvent` 解耦）、`Sources/Ducp/Core/GestureClassifier.swift`
  （`InputDisposition` / `GestureOutcome` / `GestureResult` + 纯手势判定）、
  `Sources/Ducp/Platform/GlobalInputMonitor.swift`（`GlobalInputMonitoring` 协议 +
  `CGEventTapInputMonitor`）、`Sources/Ducp/Platform/SecureInputClient.swift`
  （`SecureInputClient` 协议 + `MacSecureInputClient`），并在 `TestDoubles.swift`
  增加 `FakeSecureInput` 替身。
- **用户双击间隔**：`GestureClassifier` 不硬编码窗口，`doubleClickInterval` 由调用方
  注入（协调器将传入 `NSEvent.doubleClickInterval`），测试用显式值覆盖。
- **只抑制合格第二次点击**：只有第二次点击在间隔与距离内、且状态机返回 `.paste`
  时才返回 `.suppressAndPaste` / `.suppressAndShowConfirmation`；普通双击、Shift
  未按住、复制候选过期、确认等待期间一律 `.pass`。
- **合成事件标签**：`CGEventTapInputMonitor` 检查 `eventSourceUserData ==
  generatedEventTag`，带标记事件一律放行且不调用控制器处理器。
- **拖动复制候选**：主键按下后移动超过拖拽阈值才抬起 → `.copyCandidate`；确认等待
  期间暂停。
- **安全输入**：`MacSecureInputClient` 用 `IsSecureEventInputEnabled()` 判定全局安全
  输入（来自 Carbon.HIToolbox），AX 焦点元素按 `kAXSecureTextFieldSubrole` 子角色
  判定安全文本框；监听在安全输入开启时放行且不交给控制器。
- **监听禁用重启一次**：`tapDisabledByTimeout` / `tapDisabledByUserInput` 时只
  `CGEvent.tapEnable` 重启一次并通过 `onTapDisabled` 通知协调器，重复禁用不再重启。
- **全量回归**：`swift test` 108 个测试全部通过（此前 88 个 + 新增 20 个），
  `swift build` 成功。
- **范围说明**：未创建 `DucpCoordinator` 或任何 UI；`GlobalInputMonitoring` 协议
  按 brief 步骤 3 增加 `onTapDisabled` 属性以便协调器（Task 7）接收禁用通知。

### Task 6 评审修复报告

严格 TDD 修复 `review-e90eacc..cacbc1f` 的五条评审意见；先改测试、确认编译失败
（RED），再实现、`swift test` 全绿（GREEN），`swift build` 通过。

- **主动监听（非 `listenOnly`）**：`CGEventTapInputMonitor.start()` 改用
  `CGEventTapOptions(rawValue: 0)`（即 `.default`，主动监听），回调返回 nil 才真正
  吞掉事件；原来的 `.listenOnly` 会无条件放行，抑制无效。
- **第二次合格点击从 `mouseDown` 一直抑制到匹配的 `mouseUp`**：双击判定移到第二次
  点击的 `mouseDown`——在间隔与距离内且状态机返回 `.paste` 时，立即返回
  `.suppressAndPaste` / `.suppressAndShowConfirmation`（决定粘贴/确认），并置
  `suppressNextMouseUp`，让紧随的 `mouseUp` 也返回新增的 `.suppressOnly`
  （`disposition == .suppress, outcome == .none`），避免第二次按下漏进目标应用、
  也避免按钮卡在按下态。第一次点击（按下+抬起）完整放行。原 brief 中只送
  `mouseUp` 的双击测试已改为完整 `mouseDown`+`mouseUp` 序列。
- **`mouseDragged` 输入模型与掩码**：`InputEvent.Kind` 增加 `.mouseDragged` 及
  `primaryMouseDragged` 工厂；`CGEventTapInputMonitor` 把 `.leftMouseDragged` 加入
  `eventMask`、`convert` 和 `shouldPass`。`GestureClassifier` 跟踪拖动过程中相对按下
  位置的最远距离 `maxDragDistance`，抬起时 `maxDragDistance > dragThreshold ||`
  终点距离超阈值都算拖动 → `.copyCandidate`，因此“拖出阈值后回到按下位置附近才抬起”
  仍是复制候选。
- **重启测试用依赖注入强化**：新增 `reenableTap` 闭包接缝（生产实现由 `start()` 设为
  重新启用当前 `CFMachPort`；`stop()` 清空），`handleTapDisabled` 改为调用该接缝。
  重启测试注入计数替身，同时断言 `restartCount`、`reenableTap` 调用次数与
  `onTapDisabled` 通知次数都是 1，且重复禁用不再重启；测试全程不创建真实全局监听。
- **`FakeInputMonitor` 完整符合协议**：在 `TestDoubles.swift` 增加 `FakeInputMonitor`，
  完整实现 `GlobalInputMonitoring`（含 `onTapDisabled`），供协调器（Task 7）启停与
  禁用通知测试使用；新增对应一致性测试。
- **回归**：`swift test` 113 个测试全部通过（此前 108 个 + 新增 5 个），`swift build`
  成功。

## Task 7: 装配协调器和 SwiftUI 菜单栏界面

**文件：**
- 创建：`Sources/Ducp/Features/DucpCoordinator.swift`
- 创建：`Sources/Ducp/App/MenuBarContentView.swift`
- 创建：`Sources/Ducp/App/SettingsView.swift`
- 修改：`Sources/Ducp/App/DucpApp.swift`
- 修改：`Sources/Ducp/App/AppDelegate.swift`
- 创建：`Tests/DucpTests/DucpCoordinatorTests.swift`
- 修改：`Tests/DucpTests/TestDoubles.swift`

**接口：**
- 消费：所有 Task 1-6 的类型。
- 产出 `@MainActor final class DucpCoordinator: ObservableObject`，UI 通过 `@Published private(set) var status: DucpStatus` 读取状态。

- [x] **步骤 1：编写协调器启停与确认粘贴测试**

```swift
@MainActor
func testEnableStartsMonitorOnlyWhenBothPermissionsAreGranted() throws {
    let monitor = FakeInputMonitor()
    let coordinator = DucpCoordinator(
        permissions: FakePermissions(accessibility: true, inputMonitoring: true),
        monitor: monitor,
        copyController: FakeCopyController(result: .copied),
        pasteController: FakePasteController()
    )

    try coordinator.setEnabled(true)

    XCTAssertEqual(monitor.startCount, 1)
    XCTAssertEqual(coordinator.status, .enabled)
}

@MainActor
func testMissingPermissionKeepsMonitorStopped() throws {
    let monitor = FakeInputMonitor()
    let coordinator = DucpCoordinator(
        permissions: FakePermissions(accessibility: false, inputMonitoring: true),
        monitor: monitor,
        copyController: FakeCopyController(result: .copied),
        pasteController: FakePasteController()
    )

    XCTAssertThrowsError(try coordinator.setEnabled(true))
    XCTAssertEqual(monitor.startCount, 0)
}
```

- [x] **步骤 2：运行测试并确认失败**

运行：`swift test --filter DucpCoordinatorTests`

预期：失败，提示缺少 `DucpCoordinator`。

- [x] **步骤 3：实现协调器和菜单栏界面**

```swift
@MainActor
final class DucpCoordinator: ObservableObject {
    @Published private(set) var status: DucpStatus = .disabled

    func setEnabled(_ enabled: Bool) throws
    func openPrivacySettings()
    func confirmPendingPaste()
    func cancelPendingPaste()
}
```

在 `TestDoubles.swift` 中加入与生产协议一致的替身：

```swift
final class FakeCopyController: SelectionCopying {
    var result: CopyResult
    init(result: CopyResult) { self.result = result }
    func copySelection(strategy: TextStrategy) async -> CopyResult { result }
}

final class FakePasteController: Pasting {
    var pasteCount = 0
    func requestPaste(action: PasteAction) throws -> PasteResult {
        if action == .confirm { return .needsConfirmation }
        return try confirmPaste()
    }
    func confirmPaste() throws -> PasteResult { pasteCount += 1; return .posted }
    func cancelPaste() {}
}

final class FakePermissions: PermissionClient {
    let accessibilityGranted: Bool
    let inputMonitoringGranted: Bool
    init(accessibility: Bool, inputMonitoring: Bool) {
        accessibilityGranted = accessibility
        inputMonitoringGranted = inputMonitoring
    }
    func openPrivacySettings() {}
}

final class FakeInputMonitor: GlobalInputMonitoring {
    private(set) var startCount = 0
    func start(_ handler: @escaping (InputEvent) -> InputDisposition) throws { startCount += 1 }
    func stop() {}
}
```

`MenuBarContentView` 使用切换控件启停 `ducp`，用 `Picker` 绑定三项设置，并在缺失权限时显示“打开系统设置”按钮。`SettingsView` 复用相同的 `DucpSettings` 绑定，不显示剪贴板内容。`DucpApp` 使用 `MenuBarExtra` 提供上述菜单，并将确认模式的紧凑 AppKit 控件定位到当前鼠标屏幕坐标；确认和取消分别调用协调器方法。协调器只有在权限齐全且安全输入未开启时才把 `GestureResult.outcome == .copyCandidate` 交给 `SelectionCopyController`，成功后调用 `InteractionState.recordSuccessfulCopy(at:)`。

- [x] **步骤 4：运行协调器、全部单元测试和构建**

运行：`swift test && swift build`

预期：所有 XCTest 通过，包在 Command Line Tools 环境中成功编译。

## Task 8: 完整 Xcode 构建与手工验收

**文件：**
- 修改：`README.md`
- 修改：`docs/superpowers/specs/2026-08-01-ducp-design.md`（仅在实际行为与规格不一致时同步修正）

**接口：**
- 消费：Task 1-7 的可执行包。
- 产出：有明确权限设置和验收结论的开发者说明。

- [x] **步骤 1：安装并选中完整 Xcode 后验证工具链**

先通过 App Store 或 Apple Developer 下载页安装完整 Xcode。安装完成后运行：`sudo xcode-select -s /Applications/Xcode.app/Contents/Developer && xcodebuild -version`。

预期：输出完整 Xcode 和对应 SDK 版本；不再显示 Command Line Tools 错误。

- [ ] **步骤 2：构建应用并授予本地开发权限**

运行：`swift build -c release`，从构建产物启动 `Ducp`，然后在“系统设置 > 隐私与安全性”中授予该开发构建“辅助功能”和“输入监控”权限。

预期：菜单栏显示 `ducp`，权限状态显示为启用，Dock 中不显示应用图标。

- [ ] **步骤 3：执行手工验收矩阵（待人工 TCC 授权与手工验收）**

在 TextEdit、Safari、Finder 和 Preview 依次执行选中、自动复制、下一次双击粘贴、Shift + 双击粘贴、确认粘贴、完整选区与关键内容策略。分别在密码框、安全输入、权限撤销、60 秒超时和多显示器下重复对应场景。

预期：满足设计规格中的全部验收标准；普通双击在未激活粘贴触发时保持应用原本行为。

- [x] **步骤 4：记录可复现的结果和自动化验证结果**

在 `README.md` 写明 macOS 14+、完整 Xcode、两项系统权限、从源码运行的命令、已验证应用列表和已知限制：来源应用必须支持标准 `Cmd+C`/`Cmd+V`，安全输入期间功能暂停，Windows 版本尚未实现。

运行：`swift test && swift build -c release`

预期：自动化验证通过；手工矩阵仍待在已授权构建产物上逐项记录通过、失败原因或系统权限阻塞原因。

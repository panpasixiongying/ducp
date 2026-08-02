# ducp Finder Actions and Clipboard History Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add menu-bar Finder folder actions and an optional in-memory text clipboard history to ducp without coupling them to the existing global copy/paste coordinator.

**Architecture:** Add a `FinderFolderActions` feature object backed by injected macOS Finder, Terminal, and path-clipboard adapters. Add a main-actor `ClipboardHistoryStore` backed by the existing `ClipboardClient`, with a small plain-text write extension and a timer-driven `changeCount` monitor. Store a physical key-code/modifier shortcut binding and use a local key-down monitor only while the ducp menu is open; keep the existing global event monitor unchanged.

**Tech Stack:** Swift 6, SwiftUI `MenuBarExtra`, AppKit `NSAppleScript`, `NSWorkspace`, `NSPasteboard`, XCTest, macOS 14+.

## Global Constraints

- Target macOS 14 or newer; do not add third-party dependencies.
- Finder actions use the frontmost Finder window's displayed folder, not Finder selection state.
- The Finder actions are available only when Finder is the frontmost application and has a readable directory window.
- The terminal action opens macOS's built-in Terminal; do not add iTerm2 or terminal selection.
- The path action writes a normal POSIX path such as `/Users/mk/Documents/项目`.
- Clipboard history is disabled by default and records only text changes after it is enabled.
- Clipboard history is memory-only; it is cleared on disable, exit, and restart, and no clipboard text is written to disk, logs, network, or telemetry.
- Clipboard history records all applications' text changes while enabled, ignores empty/non-text payloads, de-duplicates by moving repeated text to the top, defaults to 20 entries, and clamps the setting to 1 through 100.
- The clipboard shortcut defaults to `Option+V`, is recorded from an arbitrary combination containing at least one modifier, and is matched only while the ducp menu window is open; never add a new global event tap for it.
- Finder automation permission is separate from existing Accessibility and Input Monitoring permissions; denied automation must not stop existing ducp copy/paste behavior.
- Existing secure-input, secure-text-field, login/lock-screen, permission, and fail-closed behavior must remain unchanged.
- Every production API added below is behind an injectable protocol or a deterministic pure boundary so it can be tested without controlling the real Finder, Terminal, or system clipboard.

---

## File Map

Create focused files:

- `Sources/Ducp/Features/ClipboardHistoryStore.swift`: main-actor in-memory history state, deduplication, limits, lifecycle, and copy action.
- `Sources/Ducp/Core/ClipboardShortcut.swift`: Codable physical key-code/modifier binding, normalization, matching, and display metadata.
- `Sources/Ducp/Features/LocalShortcutController.swift`: local menu-window key monitor and one-shot shortcut recorder.
- `Sources/Ducp/Features/FinderFolderActions.swift`: menu-facing Finder action state and error messages.
- `Sources/Ducp/Platform/FinderFolderClient.swift`: Finder AppleScript, Terminal launch, and POSIX path clipboard adapters/protocols.
- `Tests/DucpTests/ClipboardHistoryStoreTests.swift`: deterministic history and lifecycle tests.
- `Tests/DucpTests/ClipboardShortcutTests.swift`: shortcut default, modifier validation, matching, and persistence tests.
- `Tests/DucpTests/FinderFolderActionsTests.swift`: Finder action orchestration tests with fakes.

Modify existing files:

- `Sources/Ducp/Core/DucpSettings.swift`: persist history enabled/limit settings with safe defaults and clamping.
- `Sources/Ducp/Platform/PasteboardClient.swift`: add a plain-text write operation to the existing clipboard boundary.
- `Sources/Ducp/App/AppDelegate.swift`: construct and own the new feature services; start persisted history state when appropriate.
- `Sources/Ducp/App/DucpApp.swift`: inject new services into the menu view.
- `Sources/Ducp/App/MenuBarContentView.swift`: add Finder actions, history entry, local shortcut, and result/error states.
- `Sources/Ducp/App/SettingsView.swift`: add the history toggle and 1-100 limit control.
- `Resources/Ducp-Info.plist`: add the Finder automation usage description.
- `scripts/test-macos-app-bundle.sh`: validate the new usage description key.
- `README.md`: document Finder automation permission, in-memory history, shortcut scope, and the new menu actions.

---

## Task 1: Settings and Clipboard History Core

**Files:**
- Modify: `Sources/Ducp/Core/DucpSettings.swift`
- Modify: `Sources/Ducp/Platform/PasteboardClient.swift`
- Create: `Sources/Ducp/Features/ClipboardHistoryStore.swift`
- Create: `Sources/Ducp/Core/ClipboardShortcut.swift`
- Modify: `Tests/DucpTests/DucpSettingsTests.swift`
- Modify: `Tests/DucpTests/TestDoubles.swift`
- Create: `Tests/DucpTests/ClipboardHistoryStoreTests.swift`
- Create: `Tests/DucpTests/ClipboardShortcutTests.swift`

**Interfaces:**
- Consumes: the existing `ClipboardClient` interface (`changeCount`, `payloadKind`, `plainText()`).
- Produces: `DucpSettings.isClipboardHistoryEnabled`, `DucpSettings.clipboardHistoryLimit`, `DucpSettings.clipboardShortcut`, `ClipboardClient.writePlainText(_:)`, `ClipboardHistoryStore`, and `ClipboardShortcut` for the menu layer.

### Step 1: Write the failing settings tests

Extend `DucpSettingsTests` so the expected defaults include:

```swift
DucpSettings(
    isEnabled: false,
    pasteTrigger: .nextDoubleClick,
    pasteAction: .immediate,
    textStrategy: .keyContent,
    isClipboardHistoryEnabled: false,
    clipboardHistoryLimit: 20,
    clipboardShortcut: .defaultOptionV
)
```

Add tests that persist both new fields through a UUID-backed `UserDefaults` suite, and that loading a stored limit of `0` returns `1` while loading `101` returns `100`.

Run:

```sh
swift test --filter DucpSettingsTests
```

Expected result: the new tests fail to compile because the new settings fields and initializer arguments do not exist yet. Do not modify production code before observing this failure.

### Step 2: Implement settings persistence and clamping

In `DucpSettings.swift`:

- Add `isClipboardHistoryEnabled: Bool` and `clipboardHistoryLimit: Int` to `DucpSettings`.
- Add UserDefaults keys `ducp.isClipboardHistoryEnabled` and `ducp.clipboardHistoryLimit`.
- Load the enabled flag with `false` as the default.
- Load the limit with `20` as the default and normalize it using a private helper:

```swift
private static func normalizedClipboardHistoryLimit(_ value: Int) -> Int {
    min(max(value, 1), 100)
}
```

- Normalize the limit in `SettingsStore`'s `didSet` write path as well, so a SwiftUI binding cannot persist an out-of-range value.
- Update existing settings tests' explicit initializers with the two new fields.

Run the same filtered settings command and expect all settings tests to pass.

### Step 3: Write the failing shortcut and clipboard history tests

Add `ClipboardShortcutTests.swift` with tests for the default Option+V physical binding, Codable round-trip, matching only the exact key code and normalized modifier set, and rejection of a binding with no modifier. The test should use the real value type and assert on public behavior:

```swift
final class ClipboardShortcutTests: XCTestCase {
    func testDefaultIsOptionV() {
        XCTAssertEqual(
            ClipboardShortcut.defaultOptionV,
            ClipboardShortcut(keyCode: 9, modifierFlags: ShortcutModifiers.option.rawValue, keyLabel: "V")
        )
    }

    func testShortcutRoundTripsThroughCodable() throws {
        let original = ClipboardShortcut(keyCode: 12, modifierFlags: ShortcutModifiers.command.rawValue, keyLabel: "Q")
        let data = try JSONEncoder().encode(original)
        XCTAssertEqual(try JSONDecoder().decode(ClipboardShortcut.self, from: data), original)
    }

    func testShortcutMatchesExactKeyAndModifiers() {
        let shortcut = ClipboardShortcut(keyCode: 9, modifierFlags: ShortcutModifiers.option.rawValue, keyLabel: "V")
        XCTAssertTrue(shortcut.matches(keyCode: 9, modifierFlags: ShortcutModifiers.option.rawValue))
        XCTAssertFalse(shortcut.matches(keyCode: 8, modifierFlags: ShortcutModifiers.option.rawValue))
        XCTAssertFalse(shortcut.matches(keyCode: 9, modifierFlags: ShortcutModifiers.command.rawValue))
    }

    func testShortcutRequiresAtLeastOneModifier() {
        XCTAssertFalse(ClipboardShortcut(keyCode: 9, modifierFlags: 0, keyLabel: "V").hasModifier)
        XCTAssertTrue(ClipboardShortcut(keyCode: 9, modifierFlags: ShortcutModifiers.shift.rawValue, keyLabel: "V").hasModifier)
    }
}
```

Extend `DucpSettingsTests` to persist the shortcut binding alongside the history toggle and limit. Run:

```sh
swift test --filter 'DucpSettingsTests|ClipboardShortcutTests'
```

Expected result: the new tests fail to compile because `ClipboardShortcut`, its settings field, and the new Codable storage do not exist.

### Step 4: Implement shortcut value and settings persistence

Create `ClipboardShortcut.swift` with a Foundation-only value type so core tests do not depend on AppKit:

```swift
struct ClipboardShortcut: Codable, Equatable {
    let keyCode: UInt16
    let modifierFlags: UInt
    let keyLabel: String

    static let defaultOptionV = ClipboardShortcut(keyCode: 9, modifierFlags: ShortcutModifiers.option.rawValue, keyLabel: "V")

    init(keyCode: UInt16, modifierFlags: UInt, keyLabel: String)
    var displayName: String {
        let modifiers = ShortcutModifiers(rawValue: modifierFlags)
        var parts: [String] = []
        if modifiers.contains(.command) { parts.append("⌘") }
        if modifiers.contains(.option) { parts.append("⌥") }
        if modifiers.contains(.control) { parts.append("⌃") }
        if modifiers.contains(.shift) { parts.append("⇧") }
        parts.append(keyLabel.isEmpty ? "键码 \\(keyCode)" : keyLabel)
        return parts.joined()
    }

    var hasModifier: Bool {
        modifierFlags & ShortcutModifiers.all.rawValue != 0
    }

    func matches(keyCode: UInt16, modifierFlags: UInt) -> Bool {
        self.keyCode == keyCode
            && self.modifierFlags == ShortcutModifiers.normalized(modifierFlags).rawValue
    }
}
```

Define a small `ShortcutModifiers` `OptionSet` containing command, option, control, and shift bits. Normalize incoming flags to those four bits so Caps Lock, Function, and device-specific bits do not create accidental mismatches. Reject or refuse to save bindings where `hasModifier` is false. Keep the default physical V key code (`9`) and Option modifier (`.option.rawValue`) stable.

Use stable application-defined bits rather than persisting `NSEvent.ModifierFlags.rawValue` directly:

```swift
struct ShortcutModifiers: OptionSet, Codable, Equatable {
    let rawValue: UInt

    static let command = Self(rawValue: 1 << 0)
    static let option = Self(rawValue: 1 << 1)
    static let control = Self(rawValue: 1 << 2)
    static let shift = Self(rawValue: 1 << 3)
    static let all: Self = [.command, .option, .control, .shift]

    static func normalized(_ rawValue: UInt) -> Self {
        Self(rawValue: rawValue).intersection(.all)
    }
}
```

The AppKit adapter maps `NSEvent.ModifierFlags` to these four bits before creating `LocalKeyEvent`; no AppKit type crosses into the Core value type.

In `DucpSettings.swift`:

- Add `clipboardShortcut: ClipboardShortcut` with `ClipboardShortcut.defaultOptionV` as the default.
- Add `ducp.clipboardShortcut` as a JSON `Data` UserDefaults key using `JSONEncoder`/`JSONDecoder`.
- If stored data is missing or malformed, fall back to the default binding.
- Include the shortcut in `DucpSettings` equality and all explicit test initializers.

Run the same filtered command and expect all settings and shortcut tests to pass.

### Step 5: Write the failing clipboard history tests

Add a `ClipboardHistoryStoreTests` file using a dedicated fake that conforms to `ClipboardClient` and supports `writePlainText`. Cover one behavior per test:

```swift
@MainActor
final class ClipboardHistoryStoreTests: XCTestCase {
    func testStartUsesCurrentChangeCountAsBaseline() {
        let clipboard = FakeHistoryClipboard(changeCount: 4, payloadKind: .textOnly, text: "before")
        let store = ClipboardHistoryStore(clipboard: clipboard, limit: 20)
        store.start()
        store.refresh()
        XCTAssertTrue(store.items.isEmpty)
    }

    func testRefreshRecordsOnlyTextAfterBaseline() {
        let clipboard = FakeHistoryClipboard(changeCount: 4, payloadKind: .textOnly, text: "before")
        let store = ClipboardHistoryStore(clipboard: clipboard)
        store.start()
        clipboard.changeCount = 5
        clipboard.text = "after"
        store.refresh()
        XCTAssertEqual(store.items, ["after"])
    }

    func testRefreshIgnoresEmptyAndNonTextPayloads() {
        let clipboard = FakeHistoryClipboard(changeCount: 1, payloadKind: .empty, text: nil)
        let store = ClipboardHistoryStore(clipboard: clipboard)
        store.start()
        clipboard.changeCount = 2
        clipboard.payloadKind = .containsNonText
        clipboard.text = "file name"
        store.refresh()
        XCTAssertTrue(store.items.isEmpty)
    }

    func testDuplicateTextMovesToTheFront() {
        let clipboard = FakeHistoryClipboard(changeCount: 1, payloadKind: .textOnly, text: "one")
        let store = ClipboardHistoryStore(clipboard: clipboard, limit: 3)
        store.start()
        refresh(store, clipboard, to: "one", changeCount: 2)
        refresh(store, clipboard, to: "two", changeCount: 3)
        refresh(store, clipboard, to: "one", changeCount: 4)
        XCTAssertEqual(store.items, ["one", "two"])
    }

    func testLimitDropsOldestEntries() {
        let clipboard = FakeHistoryClipboard(changeCount: 1, payloadKind: .textOnly, text: "one")
        let store = ClipboardHistoryStore(clipboard: clipboard, limit: 2)
        store.start()
        refresh(store, clipboard, to: "one", changeCount: 2)
        refresh(store, clipboard, to: "two", changeCount: 3)
        refresh(store, clipboard, to: "three", changeCount: 4)
        XCTAssertEqual(store.items, ["three", "two"])
    }

    func testStopClearsHistoryAndStopsRecording() {
        let clipboard = FakeHistoryClipboard(changeCount: 1, payloadKind: .textOnly, text: "one")
        let store = ClipboardHistoryStore(clipboard: clipboard)
        store.start()
        refresh(store, clipboard, to: "one", changeCount: 2)
        store.stop()
        clipboard.changeCount = 3
        clipboard.text = "two"
        store.refresh()
        XCTAssertTrue(store.items.isEmpty)
        XCTAssertFalse(store.isRunning)
    }

    func testCopyWritesSelectedTextToClipboard() {
        let clipboard = FakeHistoryClipboard(changeCount: 1, payloadKind: .textOnly, text: "one")
        let store = ClipboardHistoryStore(clipboard: clipboard)
        store.copy("previous")
        XCTAssertEqual(clipboard.writtenPlainText, "previous")
    }
    private func refresh(
        _ store: ClipboardHistoryStore,
        _ clipboard: FakeHistoryClipboard,
        to text: String,
        changeCount: Int
    ) {
        clipboard.changeCount = changeCount
        clipboard.payloadKind = .textOnly
        clipboard.text = text
        store.refresh()
    }
}
```

The test fake must expose `changeCount`, `payloadKind`, `text`, and `writtenPlainText`; define it in the same test file and conform it to `ClipboardClient`. The helper mutates the fake before calling the real store's `refresh()`, so assertions cover behavior rather than private implementation details.

The fake's concrete shape is:

```swift
private final class FakeHistoryClipboard: ClipboardClient {
    var changeCount: Int
    var payloadKind: ClipboardPayloadKind
    var text: String?
    private(set) var writtenPlainText: String?

    init(changeCount: Int, payloadKind: ClipboardPayloadKind, text: String?) {
        self.changeCount = changeCount
        self.payloadKind = payloadKind
        self.text = text
    }

    var canReplaceTextRepresentations: Bool { payloadKind == .textOnly }
    func plainText() -> String? { text }
    func replaceTextRepresentations(with text: String) -> Bool { false }

    func writePlainText(_ text: String) {
        writtenPlainText = text
        self.text = text
        changeCount += 1
    }
}
```

Run:

```sh
swift test --filter ClipboardHistoryStoreTests
```

Expected result: the test target fails because `ClipboardHistoryStore`, its `items`, lifecycle methods, and `writePlainText` do not exist. Confirm the failure is a missing-feature compile failure, not a typo in the test fixture.

### Step 6: Add plain-text writing to the clipboard boundary

In `PasteboardClient.swift`:

- Add `func writePlainText(_ text: String)` to `ClipboardClient`.
- Implement it in `SystemPasteboardClient` by clearing the general pasteboard and setting `.string`; this operation intentionally replaces any image, file, or rich-text payload because the user explicitly selected a text history item.
- Extend `FakeClipboard` in `TestDoubles.swift` with a `writtenPlainText` property and a `writePlainText` implementation that updates its text and increments `changeCount`.
- Update any other `ClipboardClient` conformers if the compiler identifies them.

Run the full existing pasteboard tests before adding the store implementation:

```sh
swift test --filter 'PlatformAdapterTests|SelectionCopyControllerTests|PasteboardClassificationTests'
```

Expected result: existing tests remain green; the history tests still fail because the store is not implemented.

### Step 7: Implement the minimal in-memory history store

Create `ClipboardHistoryStore.swift` with this public shape:

```swift
@MainActor
final class ClipboardHistoryStore: ObservableObject {
    @Published private(set) var items: [String] = []
    @Published private(set) var isRunning = false

    init(clipboard: ClipboardClient, limit: Int = 20)
    func start()
    func stop()
    func refresh()
    func copy(_ item: String)
    func setLimit(_ limit: Int)
}
```

Implementation rules:

- `start()` first stops an existing timer, clears items, stores the current `changeCount` as baseline, marks the store running, and schedules a repeating main-run-loop `Timer` at `0.25` seconds that calls `refresh()`.
- `stop()` invalidates the timer, clears the baseline and items, and marks the store not running.
- `refresh()` returns unless running and the current `changeCount` differs from the baseline. Update the baseline before reading the payload so repeated timer ticks do not duplicate a change.
- Accept only `payloadKind == .textOnly` and a non-empty `plainText()` value. The existing payload classifier therefore rejects mixed text/file, image, PDF, RTFD, and unknown UTI payloads.
- Remove every existing equal string, insert the new text at index zero, then truncate to the normalized limit.
- `copy(_:)` calls `clipboard.writePlainText(item)`; the menu layer owns closing the panel after this method returns.
- `setLimit(_:)` normalizes to 1-100 and immediately truncates the oldest entries.

Run:

```sh
swift test --filter 'DucpSettingsTests|ClipboardHistoryStoreTests'
```

Expected result: all settings and clipboard history tests pass. Then run the complete suite to catch protocol conformance regressions:

```sh
swift test
```

Commit the focused core work:

```sh
git add Sources/Ducp/Core/DucpSettings.swift Sources/Ducp/Core/ClipboardShortcut.swift Sources/Ducp/Platform/PasteboardClient.swift Sources/Ducp/Features/ClipboardHistoryStore.swift Tests/DucpTests/DucpSettingsTests.swift Tests/DucpTests/TestDoubles.swift Tests/DucpTests/ClipboardHistoryStoreTests.swift Tests/DucpTests/ClipboardShortcutTests.swift
git commit -m "feat: add in-memory clipboard history"
```

---

## Task 2: Finder Folder Platform Service

**Files:**
- Create: `Sources/Ducp/Platform/FinderFolderClient.swift`
- Create: `Sources/Ducp/Features/FinderFolderActions.swift`
- Create: `Tests/DucpTests/FinderFolderActionsTests.swift`

**Interfaces:**
- Consumes: macOS Finder automation, `NSWorkspace`, and `NSPasteboard` behind protocol adapters.
- Produces: a main-actor `FinderFolderActions` object exposing `currentFolderURL`, `message`, `refresh()`, `openTerminal()`, and `copyPath()` for the menu view.

### Step 1: Write failing Finder action tests

Create fakes for a folder provider, terminal opener, and path writer. Add tests with explicit expected behavior:

```swift
@MainActor
final class FinderFolderActionsTests: XCTestCase {
    func testRefreshPublishesCurrentFinderFolder() {
        let folder = URL(fileURLWithPath: "/tmp/ducp-folder")
        let provider = FakeFinderFolderProvider(result: .success(folder))
        let actions = FinderFolderActions(provider: provider, terminal: FakeTerminalOpener(), pathWriter: FakePathWriter())
        actions.refresh()
        XCTAssertEqual(actions.currentFolderURL, folder)
    }

    func testRefreshClearsFolderWhenProviderFails() {
        let provider = FakeFinderFolderProvider(result: .success(URL(fileURLWithPath: "/tmp/ducp-folder")))
        let actions = FinderFolderActions(provider: provider, terminal: FakeTerminalOpener(), pathWriter: FakePathWriter())
        actions.refresh()
        provider.result = .failure(.notFinder)
        actions.refresh()
        XCTAssertNil(actions.currentFolderURL)
    }

    func testOpenTerminalUsesCachedFolderURL() {
        let folder = URL(fileURLWithPath: "/tmp/ducp-folder")
        let terminal = FakeTerminalOpener()
        let actions = FinderFolderActions(
            provider: FakeFinderFolderProvider(result: .success(folder)),
            terminal: terminal,
            pathWriter: FakePathWriter()
        )
        actions.refresh()
        actions.openTerminal()
        XCTAssertEqual(terminal.openedFolder, folder)
    }

    func testCopyPathWritesCachedFolderURL() {
        let folder = URL(fileURLWithPath: "/tmp/ducp-folder")
        let writer = FakePathWriter()
        let actions = FinderFolderActions(
            provider: FakeFinderFolderProvider(result: .success(folder)),
            terminal: FakeTerminalOpener(),
            pathWriter: writer
        )
        actions.refresh()
        actions.copyPath()
        XCTAssertEqual(writer.writtenFolder, folder)
    }

    func testActionsDoNothingWithoutCurrentFolder() {
        let terminal = FakeTerminalOpener()
        let writer = FakePathWriter()
        let actions = FinderFolderActions(
            provider: FakeFinderFolderProvider(result: .failure(.noWindow)),
            terminal: terminal,
            pathWriter: writer
        )
        actions.refresh()
        actions.openTerminal()
        actions.copyPath()
        XCTAssertNil(terminal.openedFolder)
        XCTAssertNil(writer.writtenFolder)
    }
}
```

The provider fake returns a temporary directory URL or a typed error. The terminal and path fakes record the URL they receive. Assert that actions use the cached URL from `refresh()` and do not query a stale or unrelated path during the button action.

Use these test doubles:

```swift
private final class FakeFinderFolderProvider: FinderFolderProviding {
    var result: Result<URL, FinderFolderError>
    init(result: Result<URL, FinderFolderError>) { self.result = result }
    func currentFolderURL() throws -> URL { try result.get() }
}

private final class FakeTerminalOpener: TerminalOpening {
    private(set) var openedFolder: URL?
    func openTerminal(at folderURL: URL) throws { openedFolder = folderURL }
}

private final class FakePathWriter: PathClipboardWriting {
    private(set) var writtenFolder: URL?
    func writePath(_ folderURL: URL) throws { writtenFolder = folderURL }
}
```

Run:

```sh
swift test --filter FinderFolderActionsTests
```

Expected result: the tests fail to compile because the protocols and `FinderFolderActions` do not exist.

### Step 2: Implement injectable Finder platform boundaries

Create `FinderFolderClient.swift` with these boundaries:

```swift
protocol FinderFolderProviding {
    func currentFolderURL() throws -> URL
}

protocol TerminalOpening {
    func openTerminal(at folderURL: URL) throws
}

protocol PathClipboardWriting {
    func writePath(_ folderURL: URL) throws
}
```

Define the shared error type before implementing the adapters:

```swift
enum FinderFolderError: Error, Equatable {
    case notFinder
    case noWindow
    case notDirectory
    case automationDenied
    case unavailable
}
```

Add typed errors for `notFinder`, `noWindow`, `notDirectory`, `automationDenied`, and `unavailable` so the UI can distinguish the common cases.

Production behavior:

- `MacFinderFolderProvider` checks `NSWorkspace.shared.frontmostApplication?.bundleIdentifier == "com.apple.finder"` before running the script.
- Use `NSAppleScript` with a script that counts Finder windows, gets `target of front window as alias`, and returns `POSIX path of` that alias. Convert the returned string with `URL(fileURLWithPath:)` and verify `isDirectory` using `FileManager`.
- Map AppleScript permission and no-window errors to the typed errors; do not return a previously cached folder from the provider.
- `MacTerminalOpener` uses `NSWorkspace` to open the folder URL with `/System/Applications/Utilities/Terminal.app`.
- `MacPathClipboardWriter` writes `folderURL.path` as a `.string` item to `NSPasteboard.general`.

Run the existing build to catch AppKit API and Swift concurrency errors:

```sh
swift build
```

Expected result: the new platform adapters compile, while the action tests still fail until the feature object exists.

### Step 3: Implement the menu-facing Finder action state

Create `FinderFolderActions.swift`:

```swift
@MainActor
final class FinderFolderActions: ObservableObject {
    @Published private(set) var currentFolderURL: URL?
    @Published private(set) var message: String?

    init(provider: FinderFolderProviding, terminal: TerminalOpening, pathWriter: PathClipboardWriting)
    func refresh()
    func openTerminal()
    func copyPath()
}
```

Rules:

- `refresh()` calls the provider, caches a directory URL on success, and clears the cache on every failure.
- `openTerminal()` and `copyPath()` no-op if there is no cached directory; otherwise they call the injected adapter and publish a short success message or typed failure message.
- The feature object never starts/stops the existing global input monitor.

Run:

```sh
swift test --filter FinderFolderActionsTests
```

Expected result: all Finder action tests pass.

Commit the focused Finder work:

```sh
git add Sources/Ducp/Platform/FinderFolderClient.swift Sources/Ducp/Features/FinderFolderActions.swift Tests/DucpTests/FinderFolderActionsTests.swift
git commit -m "feat: add Finder folder actions"
```

---

## Task 3: Menu-Bar Integration and Settings UI

**Files:**
- Modify: `Sources/Ducp/App/AppDelegate.swift`
- Modify: `Sources/Ducp/App/DucpApp.swift`
- Modify: `Sources/Ducp/App/MenuBarContentView.swift`
- Modify: `Sources/Ducp/App/SettingsView.swift`
- Create: `Sources/Ducp/App/ClipboardHistoryView.swift`
- Create: `Sources/Ducp/App/ShortcutRecordingView.swift`
- Create: `Sources/Ducp/Features/LocalShortcutController.swift`
- Create: `Tests/DucpTests/LocalShortcutControllerTests.swift`

**Interfaces:**
- Consumes: `ClipboardHistoryStore`, `FinderFolderActions`, `SettingsStore`, and the existing `DucpCoordinator`.
- Produces: a menu-bar UI with Finder buttons, a history toggle/limit control, a recorded local shortcut, and a clickable newest-first history list.

### Step 1: Write the failing local shortcut controller tests

Create `LocalShortcutControllerTests.swift` with a fake local event source that emits value events without AppKit. Cover exact matching, one-shot recording, `Esc` cancellation, rejection of a key with no modifier, and stop removing the handler:

```swift
@MainActor
final class LocalShortcutControllerTests: XCTestCase {
    func testMatchingShortcutTriggersOnceAndConsumesEvent() {
        let monitor = FakeLocalKeyEventMonitor()
        let controller = LocalShortcutController(eventMonitor: monitor)
        var matchCount = 0
        controller.start(shortcut: .defaultOptionV) { matchCount += 1 }
        XCTAssertTrue(monitor.emit(LocalKeyEvent(keyCode: 9, modifierFlags: ShortcutModifiers.option.rawValue, keyLabel: "V", isEscape: false)))
        XCTAssertEqual(matchCount, 1)
    }

    func testRecordingStoresNextModifiedKey() {
        let monitor = FakeLocalKeyEventMonitor()
        let controller = LocalShortcutController(eventMonitor: monitor)
        var recorded: ClipboardShortcut?
        controller.beginRecording(onRecorded: { recorded = $0 }, onCancelled: {})
        XCTAssertTrue(monitor.emit(LocalKeyEvent(keyCode: 12, modifierFlags: ShortcutModifiers.command.rawValue, keyLabel: "Q", isEscape: false)))
        XCTAssertEqual(recorded, ClipboardShortcut(keyCode: 12, modifierFlags: ShortcutModifiers.command.rawValue, keyLabel: "Q"))
    }

    func testRecordingRejectsUnmodifiedKeyAndKeepsWaiting() {
        let monitor = FakeLocalKeyEventMonitor()
        let controller = LocalShortcutController(eventMonitor: monitor)
        var recorded: ClipboardShortcut?
        controller.beginRecording(onRecorded: { recorded = $0 }, onCancelled: {})
        XCTAssertTrue(monitor.emit(LocalKeyEvent(keyCode: 12, modifierFlags: 0, keyLabel: "Q", isEscape: false)))
        XCTAssertNil(recorded)
        XCTAssertTrue(monitor.emit(LocalKeyEvent(keyCode: 13, modifierFlags: ShortcutModifiers.shift.rawValue, keyLabel: "W", isEscape: false)))
        XCTAssertNotNil(recorded)
    }

    func testEscapeCancelsRecording() {
        let monitor = FakeLocalKeyEventMonitor()
        let controller = LocalShortcutController(eventMonitor: monitor)
        var cancelled = false
        controller.beginRecording(onRecorded: { _ in }, onCancelled: { cancelled = true })
        XCTAssertTrue(monitor.emit(LocalKeyEvent(keyCode: 53, modifierFlags: 0, keyLabel: "", isEscape: true)))
        XCTAssertTrue(cancelled)
    }

    func testStopRemovesLocalHandler() {
        let monitor = FakeLocalKeyEventMonitor()
        let controller = LocalShortcutController(eventMonitor: monitor)
        controller.start(shortcut: .defaultOptionV, onMatch: {})
        controller.stop()
        XCTAssertFalse(monitor.emit(LocalKeyEvent(keyCode: 9, modifierFlags: ShortcutModifiers.option.rawValue, keyLabel: "V", isEscape: false)))
    }
}
```

Run:

```sh
swift test --filter LocalShortcutControllerTests
```

Expected result: the tests fail to compile because `LocalShortcutController`, its event-source protocol, and the value event type do not exist.

### Step 2: Implement the deterministic local shortcut controller

Create `LocalShortcutController.swift` with these interfaces:

```swift
struct LocalKeyEvent: Equatable {
    let keyCode: UInt16
    let modifierFlags: UInt
    let keyLabel: String
    let isEscape: Bool
}

protocol LocalKeyEventMonitoring: AnyObject {
    func start(_ handler: @escaping (LocalKeyEvent) -> Bool)
    func stop()
}

@MainActor
final class LocalShortcutController {
    init(eventMonitor: LocalKeyEventMonitoring)
    func start(shortcut: ClipboardShortcut, onMatch: @escaping () -> Void)
    func stop()
    func beginRecording(onRecorded: @escaping (ClipboardShortcut) -> Void, onCancelled: @escaping () -> Void)
    func cancelRecording()
}
```

Rules:

- `start` installs one local monitor. A matching event calls `onMatch` once and returns `true`/`false` according to the existing event-source convention so the matched shortcut is consumed.
- `beginRecording` switches the same controller into recording mode. The next event containing command, option, control, or shift is normalized into a `ClipboardShortcut`, passed to `onRecorded`, and consumed. `Esc` calls `onCancelled` and is consumed. An unmodified non-Escape key is consumed and recording remains active.
- `stop` removes the monitor and cancels recording.
- No method calls `CGEventTap` or a global monitor.

Add a production `NSEvent` adapter in the same file or a private platform section. It uses `NSEvent.addLocalMonitorForEvents(matching: .keyDown)` while the ducp menu window is active, converts `keyCode` and `modifierFlags` into `LocalKeyEvent`, and returns `nil` for consumed events or the original event for events that should continue.

Run:

```sh
swift test --filter LocalShortcutControllerTests
```

Expected result: all controller tests pass before any SwiftUI wiring is added.

The local event fake used by these tests is:

```swift
private final class FakeLocalKeyEventMonitor: LocalKeyEventMonitoring {
    private var handler: ((LocalKeyEvent) -> Bool)?

    func start(_ handler: @escaping (LocalKeyEvent) -> Bool) {
        self.handler = handler
    }

    func stop() {
        handler = nil
    }

    func emit(_ event: LocalKeyEvent) -> Bool {
        handler?(event) ?? false
    }
}
```

### Step 3: Add settings UI bindings and wiring compile checkpoints

Before changing the view, update `DucpApp` and `AppDelegate` constructor properties so the compiler identifies every injection point. Add `let finderFolderActions` and `let clipboardHistoryStore` to `AppDelegate`, create production adapters, and pass both to `MenuBarContentView`.

The app delegate must:

- Use a `SystemPasteboardClient` instance for the history store.
- Start the store on `applicationDidFinishLaunching` only when `settingsStore.settings.isClipboardHistoryEnabled` is true.
- Observe settings changes on the main actor; stop/start the store when the toggle changes and call `setLimit` when the limit changes.
- Keep the existing coordinator startup and confirmation panel behavior unchanged.

Run:

```sh
swift build
```

Expected result: the build identifies all view initializer and property mismatches before UI code is added.

### Step 4: Add the settings controls

In `SettingsView.swift` add:

```swift
Toggle("记录剪贴板历史", isOn: $settingsStore.settings.isClipboardHistoryEnabled)
Stepper(
    "历史数量：\\(settingsStore.settings.clipboardHistoryLimit)",
    value: $settingsStore.settings.clipboardHistoryLimit,
    in: 1...100
)
.disabled(!settingsStore.settings.isClipboardHistoryEnabled)
```

Keep the limit binding clamped by `SettingsStore`; do not create a second settings copy in the view.

Create `ShortcutRecordingView.swift` with a small stateful control:

```swift
@MainActor
struct ShortcutRecordingView: View {
    @Binding var shortcut: ClipboardShortcut
    let controller: LocalShortcutController
    @State private var isRecording = false
    @State private var message: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("剪贴板快捷键：\\(shortcut.displayName)")
            Button(isRecording ? "按下快捷键…" : "录入快捷键") {
                isRecording = true
                message = "请按下带修饰键的组合，Esc 取消"
                controller.beginRecording(
                    onRecorded: { value in
                        shortcut = value
                        isRecording = false
                        message = nil
                    },
                    onCancelled: {
                        isRecording = false
                        message = nil
                    }
                )
            }
            if let message {
                Text(message).font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}
```

The actual view must call `controller.cancelRecording()` from its disappearance path and must not expose a text field that treats key names as arbitrary strings. The binding writes the Codable physical shortcut into `SettingsStore`.

### Step 5: Add the history panel and shortcut recording UI

Create `ClipboardHistoryView.swift`:

```swift
@MainActor
struct ClipboardHistoryView: View {
    @ObservedObject var store: ClipboardHistoryStore
    let onClose: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button("返回") { onClose() }
            if store.items.isEmpty {
                Text("暂无剪贴板文本")
                    .foregroundStyle(.secondary)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 4) {
                        ForEach(store.items, id: \\.self) { item in
                            Button {
                                store.copy(item)
                                onClose()
                            } label: {
                                Text(item)
                                    .lineLimit(2)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .frame(maxHeight: 260)
            }
        }
    }
}
```

Render an empty-state message when `items` is empty. Otherwise render a scrollable newest-first list where each row is a button displaying the text (visually truncated without changing the stored string). On row click call `store.copy(item)` and then `onClose()`.

In `MenuBarContentView`:

- Add observed properties for `FinderFolderActions` and `ClipboardHistoryStore`.
- Add a `@State` flag for the history panel.
- Refresh Finder actions when the menu content appears.
- Add a “Finder 操作” section with two buttons disabled when `currentFolderURL == nil`; display `finderFolderActions.message` below the section when non-nil.
- Add a “剪贴板历史” button that toggles the history view; the button is the mouse fallback for the configured local shortcut.
- Add a “录入快捷键” control. While recording, install a local key-down monitor on the ducp menu window; save the next combination with at least one of command/option/control/shift, show its display name, let `Esc` cancel, and consume the captured event. Do not register a global event tap.
- Match the saved physical key code and normalized modifier flags through `LocalShortcutController` while the menu is open. On a match, open the history panel and consume the key event. Remove the local monitor when the menu disappears.
- Store the recorded shortcut in `settingsStore.settings.clipboardShortcut`; changing it must not change the existing global input monitor.
- When history is open, show `ClipboardHistoryView` with a back/close action; reuse the already active local shortcut controller and do not install a second monitor.
- Keep the existing enable switch, permission block, `SettingsView`, and quit button.
- Increase the fixed menu width only as needed to keep the longest Chinese labels and history rows inside the panel; keep dimensions stable.

Run:

```sh
swift build
swift test
```

Expected result: all code compiles and the existing 186 tests remain green. Shortcut matching, recording, and cancellation are covered by deterministic controller tests; full UI behavior is verified manually in Task 4.

Commit the menu integration:

```sh
git add Sources/Ducp/App/AppDelegate.swift Sources/Ducp/App/DucpApp.swift Sources/Ducp/App/MenuBarContentView.swift Sources/Ducp/App/SettingsView.swift Sources/Ducp/App/ClipboardHistoryView.swift Sources/Ducp/App/ShortcutRecordingView.swift Sources/Ducp/Features/LocalShortcutController.swift Tests/DucpTests/LocalShortcutControllerTests.swift
git commit -m "feat: expose Finder actions and clipboard history"
```

---

## Task 4: Permissions, Bundle Validation, Documentation, and QA

**Files:**
- Modify: `Resources/Ducp-Info.plist`
- Modify: `scripts/test-macos-app-bundle.sh`
- Modify: `README.md`

**Interfaces:**
- Consumes: the new Finder automation requirement and menu behavior.
- Produces: a bundle that declares its automation purpose, release docs that explain all first-run permissions, and a verified DMG.

### Step 1: Add and test the Finder automation usage description

Add this key to `Resources/Ducp-Info.plist`:

```xml
<key>NSAppleEventsUsageDescription</key>
<string>ducp 只读取最前面 Finder 窗口的当前文件夹，用于打开终端和复制文件夹路径。</string>
```

Extend `scripts/test-macos-app-bundle.sh` to run `plutil -lint` and assert the extracted value is non-empty and contains `Finder`.

Run:

```sh
./scripts/build-macos-app.sh
./scripts/test-macos-app-bundle.sh
```

Expected result: the built app manifest includes the key and the existing identifier/executable/LSUIElement checks remain green.

### Step 2: Update the README

Add a concise section explaining:

- Open a Finder folder, open the ducp menu, then use the two Finder buttons.
- The first Finder action may request Automation permission under Privacy & Security > Automation.
- Clipboard history is off by default, records only in-memory text while enabled, defaults to 20 entries, and supports 1-100.
- The configured shortcut (default `Option+V`) works only while the ducp menu is open; clicking a history row copies it immediately.
- Images, files, attachments, and empty clipboard payloads are ignored.
- History is cleared when disabled, when ducp exits, and after restart.

Do not claim that DMG installation grants any privacy permission automatically.

### Step 3: Run the complete verification suite

Run all commands from the worktree root:

```sh
git diff --check
bash -n scripts/build-macos-app.sh scripts/build-macos-dmg.sh scripts/test-macos-app-bundle.sh
swift test
swift build -c release
./scripts/build-macos-app.sh
./scripts/test-macos-app-bundle.sh
./scripts/build-macos-dmg.sh
hdiutil verify .build/release/ducp-0.1.0-macos-arm64.dmg
```

Expected result: all XCTest cases pass, release app build succeeds, the app manifest validates, and `hdiutil` reports a valid checksum. Re-run `codesign --verify --deep --strict .build/release/Ducp.app` and mount the DMG read-only to confirm it contains `ducp.app` and the `/Applications` shortcut.

### Step 4: Manual macOS acceptance

On the authorized local app:

1. Open a normal Finder folder, open the ducp menu, and verify Terminal starts in that directory.
2. Click copy path and paste into TextEdit/Terminal; verify the path is a plain POSIX path.
3. Switch away from Finder and close Finder windows; verify Finder actions disable and explain why.
4. Enable history, copy text from at least two applications, open the menu and press the configured shortcut (default `Option+V`), and verify newest-first ordering.
5. Copy the same text twice; verify it moves to the top rather than duplicating.
6. Click a history row; verify the system clipboard changes and the history panel closes.
7. Copy an image, file, and empty selection; verify none appear in history.
8. Lower the limit and verify the oldest rows are removed; disable the feature and verify the list clears.
9. Quit/relaunch ducp and verify the history is empty while the toggle/limit settings remain.
10. Type a special character or use the configured shortcut in another application while the ducp menu is closed; verify ducp does not intercept it.

Commit release hygiene after all checks:

```sh
git add Resources/Ducp-Info.plist scripts/test-macos-app-bundle.sh README.md
git commit -m "docs: document Finder automation and clipboard history"
```

Do not add `.build` artifacts, `.DS_Store`, or local signing material to the commit.

---

## Self-Review Checklist

- Finder actions, in-memory history, settings, UI, permissions, documentation, tests, and DMG verification each have a concrete task.
- Every task names exact files, interfaces, test commands, expected failures, and expected passing results.
- `ClipboardHistoryStore` uses the existing payload classifier for text-only filtering and a new explicit plain-text write method for history selection.
- Settings persist only the toggle and numeric limit; clipboard contents remain memory-only.
- The local shortcut is controlled by `LocalShortcutController` and surfaced through SwiftUI; it is never added to the existing global event monitor.
- No task introduces a Finder extension, persistent clipboard database, third-party dependency, iTerm2 support, or AI behavior.
- No unresolved placeholders or unspecified implementation steps remain.

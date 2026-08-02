# ducp Windows 版 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Build a portable Rust/Win32 Windows client that mirrors ducp's macOS copy/paste, Explorer actions, in-memory clipboard history, and menu-scoped shortcut behavior on Windows 10 22H2 and Windows 11 x64.

**Architecture:** Keep Windows code in a separate `windows/ducp-windows` Rust crate. Pure core modules own settings, shortcut normalization, history, gesture classification, and key-content extraction; Win32 adapters own hooks, clipboard messages, `SendInput`, Shell COM, terminal launch, and tray windows. A single UI-thread state coordinator connects the adapters while all platform boundaries remain injectable for tests.

**Tech Stack:** Rust stable, Microsoft `windows` crate, `serde`/`serde_json` for settings, Win32/User32/Shell/COM/Clipboard/Uiautomation APIs, Cargo, PowerShell build scripts, Windows 10 22H2 and Windows 11 x64.

## Global Constraints

- Target Windows 10 22H2 and Windows 11, x64.
- Ship a single portable `ducp.exe`; do not create an installer, service, registry startup entry, or administrator requirement.
- Use Rust with the Microsoft official `windows` crate and native Win32 tray windows; do not add a cross-platform desktop UI framework.
- Mirror the macOS behavior: selection copy, next-double-click/Shift-double-click paste, immediate/confirmation paste, key-content/entire-selection strategies, Explorer folder actions, in-memory clipboard history, and custom shortcut recording.
- Map macOS `Option+V` to Windows `Alt+V`; handle it only while the ducp tray menu window is active and never call `RegisterHotKey` for it.
- Prefer Windows Terminal through `wt.exe`; fall back to PowerShell when Windows Terminal is unavailable.
- Clipboard history is disabled by default, memory-only, newest-first, de-duplicated, limited to 20 by default, and configurable from 1 through 100.
- Ignore empty text, images, files, attachments, HTML-only payloads, and unknown clipboard formats.
- Store only settings in `%APPDATA%\\ducp\\settings.json`; never persist clipboard text, input text, paths, logs, telemetry, or network data.
- Do not request administrator rights or bypass UAC, UIPI, secure desktop, or higher-integrity target restrictions.
- Fail closed: when a platform operation is uncertain or blocked, do not synthesize keyboard input and let the original input pass through.
- Every production platform boundary has a fake or deterministic seam so core behavior is testable without controlling the real Windows desktop.
- Do not add `.build`, `target`, generated executables, DMG files, or `.DS_Store` to commits.

---

## File Map

Create the independent Windows crate:

- `windows/ducp-windows/Cargo.toml`: package metadata and the `windows`, `serde`, and `serde_json` dependencies.
- `windows/ducp-windows/src/lib.rs`: public module declarations and test-only exports.
- `windows/ducp-windows/src/core/settings.rs`: settings values, defaults, JSON persistence, and bounds.
- `windows/ducp-windows/src/core/shortcut.rs`: stable modifier bits, physical shortcut matching, and display labels.
- `windows/ducp-windows/src/core/clipboard_history.rs`: memory-only history state and clipboard-sequence baselines.
- `windows/ducp-windows/src/core/gesture_classifier.rs`: drag-end/double-click/Shift-double-click state transitions.
- `windows/ducp-windows/src/core/key_content_extractor.rs`: deterministic key-content and entire-selection strategies.
- `windows/ducp-windows/src/core/controller.rs`: platform-independent copy/paste orchestration state.
- `windows/ducp-windows/src/platform/traits.rs`: injectable clipboard, input, Explorer, terminal, path, and security interfaces.
- `windows/ducp-windows/src/platform/message_window.rs`: hidden Win32 message window and event dispatch.
- `windows/ducp-windows/src/platform/clipboard_listener.rs`: `AddClipboardFormatListener` and `CF_UNICODETEXT` adapter.
- `windows/ducp-windows/src/platform/keyboard_poster.rs`: `SendInput` adapter and injected-event tagging.
- `windows/ducp-windows/src/platform/input_hooks.rs`: `WH_MOUSE_LL` installation/removal and event conversion.
- `windows/ducp-windows/src/platform/explorer_folder.rs`: frontmost Explorer detection, Shell COM path lookup, and error mapping.
- `windows/ducp-windows/src/platform/terminal_launcher.rs`: Windows Terminal and PowerShell launch adapters.
- `windows/ducp-windows/src/platform/path_clipboard.rs`: Windows Unicode path clipboard writer.
- `windows/ducp-windows/src/platform/security.rs`: session, secure desktop, integrity-level, and password-control checks.
- `windows/ducp-windows/src/app/app_state.rs`: UI-thread state and lifecycle wiring.
- `windows/ducp-windows/src/app/tray_icon.rs`: `Shell_NotifyIconW` tray icon and menu commands.
- `windows/ducp-windows/src/app/popup_window.rs`: native menu/settings popup and menu-scoped key handling.
- `windows/ducp-windows/src/app/history_window.rs`: newest-first history list and copy-and-close interaction.
- `windows/ducp-windows/src/main.rs`: COM initialization, message loop, app construction, and shutdown.
- `windows/ducp-windows/tests/core_tests.rs`: pure core behavior tests.
- `windows/ducp-windows/tests/platform_fakes.rs`: deterministic adapter/controller tests.
- `scripts/build-windows.ps1`: clean release build and SHA-256 output.
- `README.md`: add Windows build, portable usage, and Windows-specific permission limitations.

Earlier tasks must not import types from later tasks. Later tasks consume only the public interfaces listed in each task.

## Task 1: Rust Scaffold and Pure Core

**Files:**
- Create: `windows/ducp-windows/Cargo.toml`
- Create: `windows/ducp-windows/src/lib.rs`
- Create: `windows/ducp-windows/src/core/settings.rs`
- Create: `windows/ducp-windows/src/core/shortcut.rs`
- Create: `windows/ducp-windows/src/core/clipboard_history.rs`
- Create: `windows/ducp-windows/src/core/gesture_classifier.rs`
- Create: `windows/ducp-windows/src/core/key_content_extractor.rs`
- Create: `windows/ducp-windows/tests/core_tests.rs`

**Interfaces:**
- Produces `Settings`, `SettingsStore`, `Shortcut`, `Modifiers`, `ClipboardHistory`, `PasteTrigger`, `PasteAction`, `TextStrategy`, and `GestureClassifier` for all later tasks.
- No type in this task may import `windows` crate APIs.

- [ ] **Step 1: Create the failing core tests**

Add tests with these exact behaviors:

```rust
fn temp_path(name: &str) -> std::path::PathBuf {
    std::env::temp_dir().join(format!("{name}-{}.json", std::process::id()))
}

#[test]
fn defaults_match_macos_behavior() {
    let settings = Settings::default();
    assert!(!settings.enabled);
    assert!(!settings.history_enabled);
    assert_eq!(settings.history_limit, 20);
    assert_eq!(settings.clipboard_shortcut, Shortcut::default_alt_v());
}

#[test]
fn settings_load_corrupt_json_as_defaults() {
    let path = temp_path("ducp-corrupt-settings");
    std::fs::write(&path, b"not-json").unwrap();
    let settings = SettingsStore::load(&path).unwrap();
    assert_eq!(settings, Settings::default());
}

#[test]
fn history_uses_sequence_baseline_and_deduplicates() {
    let mut history = ClipboardHistory::new(20);
    history.start(10);
    history.refresh(10, Some("before"));
    history.refresh(11, Some("one"));
    history.refresh(12, Some("two"));
    history.refresh(13, Some("one"));
    assert_eq!(history.items(), &["one", "two"]);
}

#[test]
fn history_ignores_empty_and_non_text_payloads() {
    let mut history = ClipboardHistory::new(20);
    history.start(1);
    history.refresh(2, Some(""));
    history.refresh(3, None);
    assert!(history.items().is_empty());
}

#[test]
fn history_limit_clamps_and_drops_oldest() {
    let mut history = ClipboardHistory::new(2);
    history.start(1);
    history.refresh(2, Some("one"));
    history.refresh(3, Some("two"));
    history.refresh(4, Some("three"));
    assert_eq!(history.items(), &["three", "two"]);
    history.set_limit(0);
    assert_eq!(history.limit(), 1);
}

#[test]
fn shortcut_matches_physical_key_and_normalized_modifiers() {
    let shortcut = Shortcut::new(0x56, Modifiers::ALT, "V");
    assert!(shortcut.matches(0x56, Modifiers::ALT));
    assert!(!shortcut.matches(0x57, Modifiers::ALT));
    assert!(!shortcut.matches(0x56, Modifiers::CTRL));
    assert!(!Shortcut::new(0x56, Modifiers::empty(), "V").has_modifier());
}
```

Run from `windows/ducp-windows`:

```powershell
cargo test --lib --tests
```

Expected: compilation fails because the crate and core types do not exist.

- [ ] **Step 2: Implement the crate and stable core values**

Use a stable application-defined modifier mask rather than persisting Windows API flags:

```rust
pub struct Modifiers(u32);
impl Modifiers {
    pub const ALT: Self = Self(1 << 0);
    pub const CTRL: Self = Self(1 << 1);
    pub const SHIFT: Self = Self(1 << 2);
    pub const WIN: Self = Self(1 << 3);
    pub const ALL: Self = Self(Self::ALT.0 | Self::CTRL.0 | Self::SHIFT.0 | Self::WIN.0);
    pub fn normalized(raw: u32) -> Self;
    pub fn has_modifier(self) -> bool;
}

pub struct Shortcut {
    pub key_code: u16,
    pub modifiers: Modifiers,
    pub key_label: String,
}

impl Shortcut {
    pub fn default_alt_v() -> Self;
    pub fn matches(&self, key_code: u16, modifiers: Modifiers) -> bool;
    pub fn display_name(&self) -> String;
}
```

`Settings` must default to disabled ducp, disabled history, limit 20, `Alt+V`, next double-click, immediate paste, and key-content strategy. `SettingsStore::save` writes a temporary file in the same directory and atomically replaces the JSON settings file. A malformed or missing file returns defaults; history text is never serialized.

`ClipboardHistory` must expose `start(sequence)`, `stop()`, `refresh(sequence, Option<&str>)`, `set_limit(value)`, `items()`, `limit()`, and `is_running()`. `refresh` updates its sequence baseline before filtering, ignores empty/None values, moves duplicates to index zero, and truncates from the oldest end. `stop` clears all items.

Implement `GestureClassifier` and `KeyContentExtractor` as pure values with explicit enums matching the macOS behavior. Keep platform text access out of these files.

- [ ] **Step 3: Run the core tests**

```powershell
cargo fmt -- --check
cargo clippy --all-targets --all-features -- -D warnings
cargo test --lib --tests
```

Expected: all core tests pass with no warnings.

- [ ] **Step 4: Commit the core**

```powershell
git add windows/ducp-windows
git commit -m "feat(windows): add portable ducp core"
```

## Task 2: Win32 Message Window and Clipboard/Input Adapters

**Files:**
- Create: `windows/ducp-windows/src/platform/traits.rs`
- Create: `windows/ducp-windows/src/platform/message_window.rs`
- Create: `windows/ducp-windows/src/platform/clipboard_listener.rs`
- Create: `windows/ducp-windows/src/platform/keyboard_poster.rs`
- Create: `windows/ducp-windows/tests/platform_fakes.rs`
- Modify: `windows/ducp-windows/src/lib.rs`

**Interfaces:**
- Consumes: `Modifiers`, `ClipboardHistory`, and `Settings` from Task 1.
- Produces `ClipboardClient`, `ClipboardListener`, `InputPoster`, `PlatformEvent`, and `InjectedEventTag` for Tasks 3 and 5.

- [ ] **Step 1: Write failing adapter contract tests**

Define fake adapters before production code and test these contracts:

```rust
#[test]
fn clipboard_listener_uses_current_sequence_as_baseline() {
    let mut history = ClipboardHistory::new(20);
    let mut source = FakeClipboardSource::new(4, Some("before"));
    history.start(source.sequence_number());
    source.set(5, Some("after"));
    history.refresh(source.sequence_number(), source.text());
    assert_eq!(history.items(), &["after"]);
}

#[test]
fn clipboard_writer_preserves_failure_without_mutating_history() {
    let mut history = ClipboardHistory::new(20);
    history.start(1);
    history.refresh(2, Some("previous"));
    let mut clipboard = FailingClipboard::new(7);
    assert!(clipboard.write_unicode_text("new").is_err());
    assert_eq!(history.items(), &["previous"]);
}

#[test]
fn input_poster_marks_generated_events() {
    let poster = RecordingInputPoster::default();
    poster.post_copy().unwrap();
    poster.post_paste().unwrap();
    assert!(poster.events().iter().all(|event| event.extra_info == InjectedEventTag::DUCP));
}

#[test]
fn stopping_listener_removes_update_subscription() {
    let mut listener = FakeClipboardListener::default();
    listener.start(Box::new(|| {})).unwrap();
    listener.stop();
    assert!(!listener.emit_update());
}
```

Run `cargo test --test platform_fakes` and expect missing traits/types errors.

- [ ] **Step 2: Add injectable platform traits**

```rust
pub trait ClipboardClient: Send {
    fn sequence_number(&self) -> Result<u32, PlatformError>;
    fn read_unicode_text(&self) -> Result<Option<String>, PlatformError>;
    fn write_unicode_text(&mut self, text: &str) -> Result<(), PlatformError>;
}

pub trait InputPoster: Send {
    fn post_copy(&self) -> Result<(), PlatformError>;
    fn post_paste(&self) -> Result<(), PlatformError>;
}

pub trait ClipboardListener {
    fn start(&mut self, callback: Box<dyn FnMut() + Send>) -> Result<(), PlatformError>;
    fn stop(&mut self);
}
```

`PlatformError` must distinguish unavailable window, access denied, clipboard busy, invalid format, and unexpected Win32 errors without carrying clipboard text.

- [ ] **Step 3: Implement the hidden message window**

Register a private window class, create one message-only window on the UI thread, and translate `WM_CLIPBOARDUPDATE` into an internal `PlatformEvent::ClipboardChanged`. Use `GetClipboardSequenceNumber` at listener start to establish the baseline before subscribing. Ensure `stop` calls `RemoveClipboardFormatListener` and destroys the window during shutdown.

- [ ] **Step 4: Implement Unicode clipboard access**

Use `OpenClipboard`/`GetClipboardData(CF_UNICODETEXT)` for reads and `OpenClipboard`/`GlobalAlloc`/`SetClipboardData(CF_UNICODETEXT)` for writes. Always close the clipboard handle on every error path. Do not erase non-text formats when history is reading; history selection writes only the selected Unicode text by design.

- [ ] **Step 5: Implement `SendInput`**

Create keyboard input records for `Ctrl+C` and `Ctrl+V`, set a constant `dwExtraInfo` marker, and return the Win32 error when `SendInput` posts fewer records than requested. Do not install a keyboard hook for the menu shortcut.

- [ ] **Step 6: Run Windows and core checks, then commit**

On Windows 10/11:

```powershell
cargo test --all-targets
cargo clippy --all-targets --all-features -- -D warnings
```

Commit with `git add windows/ducp-windows && git commit -m "feat(windows): add clipboard and input adapters"`.

## Task 3: Copy/Paste Controller and Low-Level Mouse Lifecycle

**Files:**
- Create: `windows/ducp-windows/src/core/controller.rs`
- Create: `windows/ducp-windows/src/platform/input_hooks.rs`
- Modify: `windows/ducp-windows/src/core/gesture_classifier.rs`
- Modify: `windows/ducp-windows/src/lib.rs`
- Modify: `windows/ducp-windows/tests/platform_fakes.rs`

**Interfaces:**
- Consumes: `ClipboardClient`, `InputPoster`, `ClipboardListener`, `PlatformEvent`, `Settings`, `GestureClassifier`, and `ClipboardHistory`.
- Produces `DucpController::set_enabled`, `DucpController::handle_mouse_event`, `DucpController::handle_clipboard_update`, and `DucpController::handle_double_click` for the UI task.

- [ ] **Step 1: Write failing controller tests**

Cover one behavior per test:

```rust
#[test]
fn enabling_starts_mouse_hook_and_clipboard_listener() {
    let context = ControllerTestContext::default();
    context.controller.set_enabled(true).unwrap();
    assert!(context.mouse_hook.started());
    assert!(context.clipboard_listener.started());
}

#[test]
fn disabling_stops_hooks_and_clears_history() {
    let context = ControllerTestContext::enabled_with_history();
    context.controller.set_enabled(false).unwrap();
    assert!(context.mouse_hook.stopped());
    assert!(context.clipboard_listener.stopped());
    assert!(context.history.items().is_empty());
}

#[test]
fn drag_end_posts_ctrl_c_only_when_enabled_and_eligible() {
    let context = ControllerTestContext::enabled();
    assert!(context.controller.handle_mouse_event(MouseEvent::selection_finished()));
    assert_eq!(context.poster.copy_count(), 1);
    assert!(context.poster.last_event_was_injected());
}

#[test]
fn next_double_click_posts_ctrl_v_once() {
    let context = ControllerTestContext::armed(PasteTrigger::NextDoubleClick);
    assert!(!context.controller.handle_double_click(DoubleClickEvent::plain()));
    assert!(context.controller.handle_double_click(DoubleClickEvent::plain()));
    assert_eq!(context.poster.paste_count(), 1);
}

#[test]
fn shift_double_click_posts_ctrl_v_without_copy_arming() {
    let context = ControllerTestContext::enabled_with_trigger(PasteTrigger::ShiftDoubleClick);
    assert!(!context.controller.handle_double_click(DoubleClickEvent::plain()));
    assert!(context.controller.handle_double_click(DoubleClickEvent::shift()));
    assert_eq!(context.poster.paste_count(), 1);
}

#[test]
fn stale_or_injected_events_pass_through() {
    let context = ControllerTestContext::enabled();
    assert!(!context.controller.handle_mouse_event(MouseEvent::injected()));
    assert_eq!(context.poster.copy_count(), 0);
}
```

Run the focused tests and expect missing controller/hook types.

- [ ] **Step 2: Implement the controller state machine**

`DucpController` owns the enabled flag, generation counter, pending-copy state, paste timeout, injected-event filter, and injected adapters. `set_enabled(false)` must stop the hook/listener, clear history, close pending confirmation, and leave the original event unmodified. `set_enabled(true)` must start both adapters only after security eligibility succeeds.

The copy path must: validate the event, post `Ctrl+C`, wait up to `COPY_WAIT_TIMEOUT = Duration::from_millis(1500)` for a clipboard sequence change, run the configured text strategy, and arm the configured paste trigger only after a successful copy. The paste path must re-check security and generation immediately before `Ctrl+V`; an unavailable check returns an error and sends no input.

- [ ] **Step 3: Implement `WH_MOUSE_LL`**

Install the hook with `SetWindowsHookExW(WH_MOUSE_LL, ...)` while enabled and remove it on disable, secure desktop, callback error, and shutdown. The low-level hook receives `WM_LBUTTONDOWN`/`WM_LBUTTONUP`, not a double-click message; recognize a double click with the previous left-button-down timestamp, `GetDoubleClickTime`, and the system double-click rectangle (`SM_CXDOUBLECLK`/`SM_CYDOUBLECLK`). Convert the result and modifier state into a platform-independent event. The callback must call `CallNextHookEx` for every event not explicitly consumed and must never perform clipboard or COM work inline.

- [ ] **Step 4: Run focused tests and commit**

```powershell
cargo test --test platform_fakes controller
cargo test --all-targets
```

Commit with `git add windows/ducp-windows && git commit -m "feat(windows): add copy and paste controller"`.

## Task 4: Explorer, Terminal, Path Clipboard, and Security Adapters

**Files:**
- Create: `windows/ducp-windows/src/platform/explorer_folder.rs`
- Create: `windows/ducp-windows/src/platform/terminal_launcher.rs`
- Create: `windows/ducp-windows/src/platform/path_clipboard.rs`
- Create: `windows/ducp-windows/src/platform/security.rs`
- Modify: `windows/ducp-windows/src/platform/traits.rs`
- Modify: `windows/ducp-windows/tests/platform_fakes.rs`

**Interfaces:**
- Consumes: `PlatformError`, `ClipboardClient`, and controller security callbacks.
- Produces `ExplorerFolderClient::current_folder`, `TerminalLauncher::open_at`, `PathClipboardWriter::write_path`, and `SecurityClient::is_eligible`.

- [ ] **Step 1: Write failing adapter tests**

Use fakes for foreground window, Shell COM result, terminal process launcher, path writer, and security state:

```rust
#[test]
fn explorer_action_uses_frontmost_window_folder_not_selection() {
    let client = FakeExplorerFolderClient::success("C:\\Users\\mk\\Documents");
    assert_eq!(client.current_folder().unwrap(), PathBuf::from("C:\\Users\\mk\\Documents"));
}

#[test]
fn explorer_action_rejects_non_explorer_and_unreadable_directory() {
    assert_eq!(FakeExplorerFolderClient::not_explorer().current_folder(), Err(PlatformError::NotExplorer));
    assert_eq!(FakeExplorerFolderClient::unreadable().current_folder(), Err(PlatformError::Unavailable));
}

#[test]
fn terminal_prefers_windows_terminal_and_falls_back_to_powershell() {
    let wt = FakeProcessLauncher::with_windows_terminal();
    TerminalLauncher::new(wt).open_at(Path::new("C:\\Work")).unwrap();
    assert_eq!(wt.last_program(), "wt.exe");
    let powershell = FakeProcessLauncher::without_windows_terminal();
    TerminalLauncher::new(powershell).open_at(Path::new("C:\\Work")).unwrap();
    assert!(powershell.last_program().ends_with("powershell.exe"));
}

#[test]
fn terminal_arguments_handle_spaces_and_single_quotes() {
    let launcher = FakeProcessLauncher::with_windows_terminal();
    TerminalLauncher::new(launcher.clone()).open_at(Path::new("C:\\A Folder\\O'Neil")).unwrap();
    assert_eq!(launcher.last_arguments(), &["-d", "C:\\A Folder\\O'Neil"]);
}

#[test]
fn security_rejects_secure_desktop_and_higher_integrity_targets() {
    assert!(!FakeSecurityClient::secure_desktop().is_eligible());
    assert!(!FakeSecurityClient::higher_integrity_target().is_eligible());
}
```

- [ ] **Step 2: Implement Explorer Shell COM lookup**

Initialize COM on the UI thread with `CoInitializeEx`. Confirm the foreground window class is `CabinetWClass` or `ExploreWClass`. Enumerate `IShellWindows`, match `IWebBrowserApp.HWND`, read `LocationURL`, decode a `file:` URL, and validate `Path::is_dir` plus readability. Return a fresh result every call; never return a prior cached folder.

- [ ] **Step 3: Implement terminal and path adapters**

Find `wt.exe` with `SearchPathW`. Build a quoted Windows Terminal argument list with `-d` and the directory. If absent, call `ShellExecuteExW` for PowerShell with `lpDirectory` set to the folder and no unescaped shell command. Use `CF_UNICODETEXT` for the path writer and map clipboard-busy errors.

- [ ] **Step 4: Implement security checks**

Detect Winlogon/secure desktop and inactive sessions. Compare target-process integrity level with ducp before attempting `SendInput`. Use UI Automation only to reject controls explicitly identified as password fields; an unavailable UIA query must not be treated as proof that a field is safe. Keep all failures typed and fail closed.

- [ ] **Step 5: Run adapter tests and commit**

```powershell
cargo test --test platform_fakes explorer terminal security
cargo test --all-targets
```

Commit with `git add windows/ducp-windows && git commit -m "feat(windows): add Explorer and security adapters"`.

## Task 5: Native Tray UI, History Panel, and Menu-Scoped Shortcut

**Files:**
- Create: `windows/ducp-windows/src/app/app_state.rs`
- Create: `windows/ducp-windows/src/app/tray_icon.rs`
- Create: `windows/ducp-windows/src/app/popup_window.rs`
- Create: `windows/ducp-windows/src/app/history_window.rs`
- Modify: `windows/ducp-windows/src/main.rs`
- Modify: `windows/ducp-windows/src/lib.rs`
- Modify: `windows/ducp-windows/tests/platform_fakes.rs`

**Interfaces:**
- Consumes: `DucpController`, Explorer/terminal/path/security clients, `SettingsStore`, `ClipboardHistory`, and `Shortcut`.
- Produces the user-facing portable tray app and `AppState` lifecycle (`open_menu`, `close_menu`, `record_shortcut`, `select_history_item`, `shutdown`).

- [ ] **Step 1: Write failing UI-state tests**

Test state transitions without real windows:

```rust
#[test]
fn opening_menu_refreshes_explorer_and_installs_local_shortcut_handler() {
    let mut app = AppStateTestContext::new();
    app.state.open_menu();
    assert!(app.explorer.refresh_count() == 1);
    assert!(app.local_shortcut_handler.is_installed());
}

#[test]
fn closing_menu_removes_local_shortcut_handler() {
    let mut app = AppStateTestContext::open();
    app.state.close_menu();
    assert!(!app.local_shortcut_handler.is_installed());
}

#[test]
fn alt_v_opens_history_only_when_menu_is_active() {
    let mut app = AppStateTestContext::new();
    assert!(!app.state.handle_key(LocalKeyEvent::alt_v()));
    app.state.open_menu();
    assert!(app.state.handle_key(LocalKeyEvent::alt_v()));
    assert!(app.state.history_is_open());
}

#[test]
fn recording_accepts_modified_key_and_esc_cancels() {
    let mut app = AppStateTestContext::open();
    app.state.begin_recording();
    assert!(!app.state.handle_key(LocalKeyEvent::unmodified("Q")));
    assert!(app.state.handle_key(LocalKeyEvent::ctrl_q()));
    assert_eq!(app.state.settings().clipboard_shortcut, Shortcut::new(0x51, Modifiers::CTRL, "Q"));
    app.state.begin_recording();
    assert!(app.state.handle_key(LocalKeyEvent::escape()));
    assert!(!app.state.is_recording());
}

#[test]
fn history_row_writes_text_then_closes_history_panel() {
    let mut app = AppStateTestContext::history_open();
    assert!(app.state.select_history_item("previous"));
    assert_eq!(app.clipboard.last_write(), Some("previous"));
    assert!(!app.state.history_is_open());
}

#[test]
fn explorer_buttons_disable_when_current_folder_is_missing() {
    let app = AppStateTestContext::without_explorer_folder();
    assert!(!app.state.explorer_actions_enabled());
}
```

- [ ] **Step 2: Implement `AppState` and settings lifecycle**

`AppState` owns `SettingsStore`, `DucpController`, `ClipboardHistory`, platform adapters, the popup-active flag, history-active flag, and recording state. A settings change maps exactly as follows: `enabled` calls `DucpController::set_enabled`, `history_enabled` calls `ClipboardHistory::start/stop` and `ClipboardListener::start/stop`, `history_limit` calls `ClipboardHistory::set_limit`, and mode/shortcut fields update the controller or active popup state. Shutdown must stop hooks/listeners before destroying the message window.

- [ ] **Step 3: Implement tray icon and native popup**

Use `Shell_NotifyIconW` for the tray icon and a small `CreateWindowExW` popup for controls. Handle `WM_COMMAND`, `WM_CLOSE`, `WM_ACTIVATE`, `WM_KEYDOWN`, and `WM_SYSKEYDOWN`. Match the saved physical key code plus normalized modifiers only in the popup; consume a matching `Alt+V` event and open the history window. Do not call `RegisterHotKey`, install another keyboard hook, or process the shortcut after `WM_ACTIVATE` indicates the popup is inactive.

- [ ] **Step 4: Implement settings/history controls**

Create native controls for the enable toggle, three mode selectors, history toggle/limit, shortcut recording button, Explorer buttons, history rows, and exit. Disable Explorer buttons when the adapter has no current folder. A history row must call `ClipboardClient.write_unicode_text` before closing the history window; a failed write leaves the history window open and shows the typed error.

- [ ] **Step 5: Run UI-state tests and Windows smoke tests**

```powershell
cargo test --test platform_fakes app_state
cargo test --all-targets
cargo build --release
```

Manually verify on Windows 10 22H2 and Windows 11 x64 that tray open/close removes the local handler, `Alt+V` does not alter typing in another app, and Explorer/terminal/history actions match the macOS behavior.

- [ ] **Step 6: Commit the app**

```powershell
git add windows/ducp-windows
git commit -m "feat(windows): add native tray application"
```

## Task 6: Portable Release Script, Documentation, and Final QA

**Files:**
- Create: `scripts/build-windows.ps1`
- Modify: `README.md`
- Create: `windows/ducp-windows/README.md`

**Interfaces:**
- Consumes: the completed Cargo crate and release behavior from Tasks 1-5.
- Produces: a documented portable Windows executable and reproducible SHA-256 output.

- [ ] **Step 1: Add failing release checks**

Add a PowerShell smoke script section that fails when the release executable is missing, not an `.exe`, or has no SHA-256 output. Before implementation, run:

```powershell
powershell -NoProfile -File scripts/build-windows.ps1
```

Expected: fail because the script and Windows crate do not yet exist.

- [ ] **Step 2: Implement the release script**

`build-windows.ps1` must run `cargo fmt -- --check`, `cargo test --all-targets`, `cargo build --release`, copy `target/release/ducp.exe` to `dist/ducp.exe`, and write `dist/ducp.exe.sha256` using `Get-FileHash`. It must fail on any command error and never copy `target` or test artifacts into `dist`.

- [ ] **Step 3: Document portable usage**

Add a README section that states Windows 10 22H2/11 x64 support, portable `ducp.exe` usage, no administrator requirement, `%APPDATA%\\ducp\\settings.json` settings location, memory-only clipboard history, Explorer/Windows Terminal fallback, `Alt+V` menu scope, and SmartScreen/code-signing notes. Do not claim that the executable grants macOS permissions or silently installs a service.

- [ ] **Step 4: Run final Windows QA**

On a clean Windows 10 22H2 and Windows 11 x64 machine:

```powershell
powershell -NoProfile -File scripts/build-windows.ps1
Get-AuthenticodeSignature dist/ducp.exe
Get-FileHash dist/ducp.exe -Algorithm SHA256
```

Run the complete manual matrix from the design: copy/paste modes, Explorer actions, Windows Terminal fallback, history filtering/dedup/limit/lifecycle, shortcut recording, locked/security desktop, elevated target, and menu-closed input pass-through.

- [ ] **Step 5: Commit release materials**

```powershell
git add scripts/build-windows.ps1 README.md windows/ducp-windows/README.md
git commit -m "docs(windows): add portable release workflow"
```

## Completion Checklist

- [ ] `cargo test --all-targets` passes on Windows 10 22H2 and Windows 11 x64.
- [ ] `cargo build --release` produces one portable `ducp.exe`.
- [ ] `dist/ducp.exe.sha256` matches the distributed executable.
- [ ] No installer, registry startup entry, service, admin elevation, clipboard history file, log, telemetry, or network behavior was added.
- [ ] `Alt+V` is consumed only while the ducp popup is active.
- [ ] Explorer and Windows Terminal/PowerShell actions use the current displayed folder, not selection state.
- [ ] Full manual matrix is recorded in the release report.

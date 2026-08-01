# Task 7 Report: Coordinator Assembly & SwiftUI Menu Bar UI

## Files

- `Sources/Ducp/Features/DucpCoordinator.swift` (new) — `DucpStatus`, `DucpPermissionError`,
  and the `@MainActor final class DucpCoordinator: ObservableObject` that assembles every
  Task 1-6 type: start/stop the global monitor, drive the gesture classifier, and orchestrate
  copy / paste / confirmation through the injected protocol boundaries.
- `Sources/Ducp/App/MenuBarContentView.swift` (new) — the menu bar window content: enable
  toggle, missing-permission "open system settings" button, the three setting pickers, and quit.
- `Sources/Ducp/App/SettingsView.swift` (new) — the three pickers bound to the shared
  `SettingsStore`; shows no clipboard content.
- `Sources/Ducp/App/DucpApp.swift` (modified) — `MenuBarExtra` hosting the content view.
- `Sources/Ducp/App/AppDelegate.swift` (modified) — builds production dependencies, honors the
  persisted enabled preference at launch, and presents/dismisses the compact confirmation
  `NSPanel` at the current mouse screen location on `.pendingConfirmation`.
- `Sources/Ducp/Core/DucpSettings.swift` (modified, **justified scope addition**) —
  `SettingsStore` now conforms to `ObservableObject` with `@Published var settings` so the
  settings store is the single source of truth shared by the UI (bindings) and the coordinator
  (reads on every event). Public API unchanged; `DucpSettingsTests` untouched and passing.
- `Tests/DucpTests/DucpCoordinatorTests.swift` (new) — 15 tests (see TDD).
- `Tests/DucpTests/TestDoubles.swift` (modified) — added `FakeCopyController`,
  `FakePasteController`, and `FakePermissions`, verbatim-conformant to the brief.

`Sources/Ducp/Features/SelectionCopyController.swift` was touched during development
(`@preconcurrency` experiment) and reverted; `git diff` confirms it is byte-for-byte unchanged.

## Interfaces

```swift
enum DucpStatus: Equatable { case disabled, enabled, pendingConfirmation }
enum DucpPermissionError: Error, Equatable { case missingPermission }

@MainActor
final class DucpCoordinator: ObservableObject {
    @Published private(set) var status: DucpStatus = .disabled
    var interactionState = InteractionState.idle   // internal, observable for tests
    var permissionsGranted: Bool { ... }
    func setEnabled(_ enabled: Bool) throws
    func openPrivacySettings()
    func confirmPendingPaste()
    func cancelPendingPaste()
}
```

Init takes the four brief-mandated injectables (`permissions: PermissionClient`,
`monitor: GlobalInputMonitoring`, `copyController: SelectionCopying`,
`pasteController: Pasting`) plus three defaults so the brief's test code compiles verbatim:
`settingsStore: SettingsStore = SettingsStore()`, `secureInput: SecureInputClient =
MacSecureInputClient()`, and `doubleClickInterval: () -> TimeInterval = { NSEvent.doubleClickInterval }`.

## Behavior

### Start / stop
- `setEnabled(true)` starts the monitor **only** when both permissions are granted;
  otherwise it throws `DucpPermissionError.missingPermission`, leaves `status == .disabled`,
  and never calls `monitor.start` (covered by the brief's two tests).
- `setEnabled(false)` stops the monitor and resets classifier / interaction state.
- The classifier is rebuilt on each enable with the live `NSEvent.doubleClickInterval`
  (injectable for deterministic tests).
- The monitor's `onTapDisabled` callback is bounced to the main actor via
  `Task { @MainActor in ... }` and flips `status` back to `.disabled`.

### Event handling
- `handleInput` first returns `.pass` (no controller interaction) when secure input is active
  OR the accessibility-focus element is a secure text field.
- The installed event handler runs synchronously on the main actor
  (`MainActor.assumeIsolated` guarded by `Thread.isMainThread`) so the tap callback gets a
  real `.pass`/`.suppress` disposition; the classifier and interaction state are only ever
  touched on the main actor. Side effects are bounced via `Task { @MainActor in ... }`.
- `.copyCandidate` is handed to `SelectionCopyController` **only** when permissions are
  granted and secure input is off; on `.copied` it calls
  `InteractionState.recordSuccessfulCopy(at:)` to arm the next-double-click paste.
- `.paste` → `requestPaste(action: .immediate)`.
- `.showConfirmation` → `requestPaste(action: .confirm)` returns `.needsConfirmation`
  (no keyboard event), then `beginConfirmation()` and `status = .pendingConfirmation`.

### Confirmation lifecycle
- `confirmPendingPaste()` is a no-op unless `.pendingConfirmation`; it posts exactly one
  `Cmd+V` via `pasteController.confirmPaste()` **before** `resolveConfirmation(paste: true)`,
  satisfying the Task 2 deferred verification.
- `cancelPendingPaste()` calls `cancelPaste()` (no event) and resolves to `.enabled`.
- Cancel-then-confirm and duplicate-confirm both post nothing extra (Task 5 deferred items).

## TDD (RED / GREEN)

- **RED**: `swift test --filter DucpCoordinatorTests` failed to compile with
  `error: cannot find type 'DucpCoordinator' in scope` (and cascading
  `type 'Equatable' has no member 'enabled'`).
- **GREEN (focused)**: `swift test --filter DucpCoordinatorTests` — **15/15 pass**.
- **GREEN (full)**: `swift test` — **128/128 pass** (113 pre-existing + 15 new),
  `swift build` — **PASS, 0 warnings**, Swift 6 strict concurrency clean.

## Commands

- `swift test` — 128/128 pass.
- `swift build` — Build complete, no warnings.
- `git diff --check` — clean.

## Concurrency note

The only deviation from a pure `Task { @MainActor in ... }` handler is the synchronous
disposition return: the tap callback must answer `.pass`/`.suppress` inline, so the handler
asserts main-thread isolation (`Thread.isMainThread` guard + `MainActor.assumeIsolated`).
This is sound because `CGEventTapInputMonitor` installs its run-loop source on
`CFRunLoopGetMain()`, so the callback fires on the main thread. The non-isolated async
`SelectionCopying` (a deliberate Task 5 design) is called from the coordinator's main-actor
`Task` through a private `SendableCopyController: @unchecked Sendable` box so no non-Sendable
existential crosses the send boundary; the box is safe because the copy controller is stateless
and its `NSPasteboard`/`CGEvent` adapters are thread-safe.

## Commit

- `82c9349` `feat: wire coordinator and menu bar UI with injectable protocols`
  (only the eight Task 7 files; `git status` clean after commit; `SelectionCopyController.swift`
  unchanged).

## Self-Check

- The brief's two required tests are reproduced verbatim and pass.
- The four additional confirmation/lifecycle tests required by the deferred Task 2/5 items pass
  (cancel-then-confirm, duplicate confirm, paste-before-resolve, no-op outside pending).
- Safety constraints preserved: no clipboard content in UI; secure input ⇒ pass/no event;
  confirmation posts only on explicit confirm; missing permissions ⇒ `setEnabled` throws and
  no monitor starts; copy candidates gated on permissions + non-secure input.
- `SettingsStore` observable change is the only file beyond the brief's list, required by
  "settings store is source of truth" for the SwiftUI bindings.

## Concerns

- **Toggle reflects runtime, not preference**: the enable toggle reads `coordinator.status ==
  .enabled`. If the OS disables the event tap, status flips to `.disabled` and the toggle turns
  off while `settings.isEnabled` stays `true`; the next launch retries. This is the intended
  "reality over preference" behavior.
- **`interactionState` is internal** (not private) purely so tests can arm/observe it
  deterministically instead of racing the async copy path.
- **Confirmation panel**: positioned at `NSEvent.mouseLocation` and shown with
  `orderFrontRegardless()`; dismissal is via the cancel/confirm buttons or the coordinator
  status change. Outside-click dismissal is intentionally not implemented (bounded minimum).

---

# Task 7 Fix Round 1

## Status

All six independent-reviewer findings addressed and verified. Focused and full suites pass,
build is clean (0 warnings), `git diff --check` clean. Working tree clean after commit.

## Commit

- `20cee0c` `fix: re-gate paste and fail closed on unsafe sessions`

## Files

- New `Sources/Ducp/Platform/SessionSecurityClient.swift` — `SessionSecurityClient` protocol
  (`isUnsafeSession`) + `MacSessionSecurityClient` (reads `CGSessionCopyCurrentDictionary`;
  nil dictionary / `CGSSessionScreenIsLocked` / not-on-console ⇒ unsafe; fail-closed).
- New `Sources/Ducp/Core/ActionEligibility.swift` — reusable `ActionEligibilityChecking`
  boundary + production `ActionEligibilityChecker` (permissions + secure input + secure text
  focus + session security).
- New `Sources/Ducp/Platform/CoordinatorPlatform.swift` — `CoordinatorPlatform` protocol
  (`doubleClickInterval`, `isMainThread`) + `AppKitCoordinatorPlatform` returning live
  `NSEvent.doubleClickInterval` / `Thread.isMainThread`.
- `Sources/Ducp/Features/DucpCoordinator.swift` — injects `sessionSecurity`, `platform`,
  `eligibility`; fail-closed session handling; eligibility re-check before every generated
  event; confirmation blocked by new unsafe state resolves without posting; persisted
  `isEnabled` synced on enable/disable/tap-disable/unsafe-session.
- `Sources/Ducp/Features/SelectionCopyController.swift` — eligibility re-check immediately
  before `poster.postCopy()`; ineligible ⇒ `.unavailable`, no event.
- `Sources/Ducp/Features/PasteController.swift` — eligibility re-check immediately before
  `poster.postPaste()` in immediate and confirm paths; ineligible ⇒ `.unavailable`.
- `Sources/Ducp/App/AppDelegate.swift` — production assembly shares one
  `ActionEligibilityChecker` across coordinator, copy and paste controllers.
- `Sources/Ducp/App/MenuBarContentView.swift` — toggle `get` reads
  `settingsStore.settings.isEnabled` as the single authoritative preference/runtime model.
- `Tests/DucpTests/{TestDoubles,DucpCoordinatorTests,PasteControllerTests,SelectionCopyControllerTests}.swift`
  — new fakes (`FakeSessionSecurity`, `FakeEligibility`, `FakeCoordinatorPlatform`), mutable
  `FakePermissions`, 16 new tests.

## Findings Addressed

1. **HIGH — paste not re-gated.** `apply(.paste)` and `confirmPendingPaste()` now re-check
   `eligibility.isEligible` immediately before every generated `Cmd+V`; `PasteController`
   re-checks at the posting boundary and returns `.unavailable` when blocked. A blocked
   pending confirmation resolves/cancels without posting.
2. **HIGH — copy check before async task.** `SelectionCopyController.copySelection` performs
   the final permission/security check immediately before `postCopy()`, so state changes
   between coordinator dispatch and the actual `Cmd+C` are caught. `testCopyRechecksEligibilityImmediatelyBeforePosting`
   (controller) and `testCopyBoundaryRechecksEligibilityAfterDispatch` (coordinator
   transition test) cover it.
3. **HIGH — login/lock not detected.** `SessionSecurityClient` injected; coordinator fails
   closed at monitor start, on every event (stop monitor, pass through), and when resolving
   a pending confirmation; copy/paste controllers fail closed at the boundary.
4. **HIGH — tap disabled self-re-enable vs. disabled status.** `handleTapDisabled()` now
   performs a full `stopMonitor()`: stops the tap, clears classifier/interaction state, sets
   status `.disabled`, and persists `isEnabled = false`, so runtime state matches monitor
   behavior (fail-closed stop/reset).
5. **MEDIUM — toggle vs. persisted settings.** `startMonitor`/`stopMonitor`/teardown paths
   write `settingsStore.settings.isEnabled`; menu binding reads `settingsStore.settings.isEnabled`
   only. Enable failure and tap failure now leave preference and toggle consistent.
6. **MEDIUM — NSEvent/Thread direct use.** `NSEvent.doubleClickInterval` and
   `Thread.isMainThread` moved behind the injected `CoordinatorPlatform`; live values are
   still used in production via `AppKitCoordinatorPlatform`.

## RED / GREEN

- **RED** (`swift test --filter DucpCoordinatorTests`, behavior stubbed out of the
  coordinator): **6 test cases / 13 assertion failures** — the new fail-closed tests
  (`testImmediatePasteDoesNotPostWhenIneligible`, `testConfirmBlockedByIneligibleStateDoesNotPost`,
  `testConfirmBlockedByUnsafeSessionStopsMonitor`, `testCopyCandidateDoesNotDispatchWhenIneligible`,
  `testRuntimeUnsafeSessionStopsMonitorAndPasses`, `testTapDisabledStopsMonitorAndPersistsDisabled`)
  failed against the pre-fix behavior.
- **GREEN (focused)**: `swift test --filter DucpCoordinatorTests` — **26/26 pass**.
- **GREEN (full)**: `swift test` — **144/144 pass** (128 pre-existing + 16 new),
  `swift build` — **PASS, 0 warnings**, `git diff --check` — clean.

## Commands

- `swift build` — Build complete, no warnings.
- `swift test --filter DucpCoordinatorTests` — 26/26 pass.
- `swift test` — 144/144 pass.
- `git diff --check` — clean.

## Concerns

- The brief's two verbatim enable/disable tests now pass an explicit
  `sessionSecurity: FakeSessionSecurity(isUnsafeSession: false)`. This is required for
  determinism: the default `MacSessionSecurityClient` reads the real machine lock state, and
  the dev/CI machine at the time of this round had a locked screen (frontmost
  `com.apple.loginwindow`). The assertions are otherwise unchanged.
- `MacSessionSecurityClient` reads the private `CGSSessionScreenIsLocked` key in the session
  dictionary because `kCGSessionOnConsoleKey` alone does not change on the lock screen. It
  fails closed (nil dictionary ⇒ unsafe), so no copy/paste/monitoring occurs even if the key
  were ever absent.
- Permissions revoked at runtime (not secure input / not lock) leave status `.enabled` while
  all copy/paste actions fail closed at the eligibility gate. This is safe but the menu status
  does not flip to `.disabled` until the next disable/tap-disable/unsafe-session event; out of
  scope for this round.

---

# Task 7 Fix Round 2

## Status

All four scoped re-review findings (A–D) addressed and verified. Focused and full suites pass,
build is clean (0 warnings), `git diff --check` clean. Working tree clean after commit.

## Commit

- `2405a75` `fix: fail closed on unsafe session, controller refusal, stale tap callbacks`

## Files

- `Sources/Ducp/Platform/SessionSecurityClient.swift` — extracted a pure static classifier
  `MacSessionSecurityClient.isUnsafeSession(_ dict: [String: Any]?) -> Bool`; the instance
  property delegates to it with the live `CGSessionCopyCurrentDictionary()` result. Safe only
  when the session dictionary exists and on-console + login-done are both present, `Bool`, and
  `true`; the private locked key is treated as locked when present-and-true, unknown/ill-typed
  when present-non-Bool, and unlocked when absent (macOS only writes the key while locked).
  Any other value, including a nil dictionary, is unsafe (fail-closed). No App Store
  compatibility claim is made for the private session-dictionary detail.
- `Sources/Ducp/Features/DucpCoordinator.swift` — new `failClosedStop()` used whenever a
  controller refuses at its posting boundary with `.unavailable`: resolves/cancels any pending
  confirmation without a key event, then stops the monitor, clears classifier/interaction
  state, sets `status = .disabled`, and persists `isEnabled = false`. Wired into immediate
  paste, confirm paste, and the async copy task. Added a `nonisolated(unsafe) monitorGeneration`
  counter bumped on every successful start and stop; the `onTapDisabled` callback captures the
  generation at emission time and the main-actor bounce no-ops when the generation no longer
  matches, so stale callbacks can't stop a re-enabled monitor. `monitor.start` throwing now
  calls `stopMonitor()` (resetting state and persisting disabled) before rethrowing the
  original error unmasked.
- `Tests/DucpTests/SessionSecurityClientTests.swift` (new) — 6 pure classification tests.
- `Tests/DucpTests/DucpCoordinatorTests.swift` — rewritten the async copy boundary test to be
  deterministic; 4 new tests (immediate/confirm boundary `.unavailable`, stale tap-disabled
  callback, start failure).
- `Tests/DucpTests/TestDoubles.swift` — new `SequencedEligibility` (call-order eligibility)
  and `ThrowingInputMonitor` (start always throws) test doubles.

## Findings Addressed

- **A. HIGH — `MacSessionSecurityClient` not fully fail-closed.** Now validates
  `kCGSessionLoginDoneKey` (public) in addition to `kCGSessionOnConsoleKey`, and treats a
  present-but-non-Boolean locked value as unsafe instead of safe. Pure classification tests
  cover normal safe, login-not-completed, off-console, locked, and missing/malformed values.
- **B. HIGH — controller `.unavailable` ignored by coordinator.** Immediate paste, confirm
  paste, and async copy now fail-close on `.unavailable`: confirmation is resolved/cancelled
  without a key event, monitor/classifier/interaction state are reset, `status` is `.disabled`,
  and persisted `isEnabled` is `false`. The async copy test is now deterministic via a
  `SequencedEligibility([true, false])` fake (coordinator check true → controller boundary
  check false) plus a `waitUntil` that waits for the disabled state.
- **C. MEDIUM — stale tap-disabled callback.** Generation/token captured by the callback and
  invalidated at start/stop; stale callbacks no-op. Deterministic fake-monitor test queues an
  old callback, re-enables, fires it (no-op), then fires a fresh callback (stops), proving both
  the stale guard and that the mechanism still works.
- **D. Original finding 5 still open — `monitor.start` throw leaves stale state.** Any start
  failure now calls `stopMonitor()` and persists `isEnabled = false` before rethrowing the
  original error; `ThrowingInputMonitor` test verifies state, persistence, and that the exact
  `InputMonitorError.tapCreationFailed` is rethrown (not masked).

## RED / GREEN

- **RED** (`swift test --filter SessionSecurityClientTests`): compile error —
  `instance member 'isUnsafeSession' cannot be used on type 'MacSessionSecurityClient'`
  (static classifier did not yet exist); 6 test cases blocked by the compile failure.
- **RED** (`swift test --filter DucpCoordinatorTests`): **5 test cases / 15 assertion failures** —
  `testImmediatePasteBoundaryUnavailableFailCloses`, `testConfirmPasteBoundaryUnavailableFailCloses`,
  `testCopyBoundaryRechecksEligibilityAfterDispatch`, `testStaleTapDisabledCallbackDoesNotStopReenabledMonitor`,
  `testMonitorStartFailureResetsStateAndPersistsDisabled` all failed against the pre-fix behavior.
- **GREEN (focused)**: `swift test --filter SessionSecurityClientTests` — **6/6 pass**;
  `swift test --filter DucpCoordinatorTests` — **30/30 pass**;
  `swift test --filter PasteControllerTests` — **8/8 pass**;
  `swift test --filter SelectionCopyControllerTests` — **9/9 pass**.
- **GREEN (full)**: `swift test` — **154/154 pass** (144 pre-existing + 10 new),
  `swift build` — **PASS, 0 warnings**, `git diff --check` — clean.

## Commands

- `swift build` — Build complete, no warnings.
- `swift test --filter SessionSecurityClientTests` — 6/6 pass.
- `swift test --filter DucpCoordinatorTests` — 30/30 pass.
- `swift test` — 154/154 pass.
- `git diff --check` — clean.

## Concerns

- **Locked-key absence is treated as unlocked.** `CGSSessionScreenIsLocked` is absent when the
  screen is unlocked (verified via `ioreg` and production polling implementations); macOS only
  writes the key while locked. Treating absence as unlocked is therefore the only reading that
  both fails closed on every genuinely-unsafe state (login-not-done, off-console, locked,
  ill-typed) and lets the app run on a normal unlocked Mac. Strictly requiring the key to be
  present would leave the app permanently disabled. The classification, and this reasoning,
  are documented in the source.
- **`monitorGeneration` is `nonisolated(unsafe)`.** This is sound because the tap-disabled
  callback fires on the main thread (the `CGEventTapInputMonitor` run-loop source is installed
  on the main run loop), i.e. the same serialization domain as the main-actor writes.
- **Immediate-paste throw is not fail-closed.** A `poster` throw from `requestPaste(.immediate)`
  (event-creation failure, not ineligibility) is still swallowed via `try?` and does not
  fail-close, preserving the prior behavior; only `.unavailable` (ineligibility at the boundary)
  triggers fail-close.
- **`waitUntil`/main-actor yield polling** for the deterministic copy-boundary and stale-callback
  tests follows the existing test-suite pattern; outcomes are deterministic regardless of Task
  ordering because the eligibility sequence and generation capture are both stable.
- The brief's two verbatim enable/disable tests still pass with the explicit
  `sessionSecurity: FakeSessionSecurity(isUnsafeSession: false)` required since round 1
  (real machine was screen-locked during development); no assertion changed.

---

# Task 7 Fix Round 3

## Status

Both scoped re-review findings (1 HIGH, 1 MEDIUM) addressed and verified. Focused and full
suites pass, build is clean (0 warnings), `git diff --check` clean. Working tree clean after
commit. Prior fix rounds 1–2 behavior preserved (no rewrites).

## Commit

- `2c02ebd` `fix: fail closed on unknown lock state, stale copy generation, runtime permit`

## Files

- `Sources/Ducp/Platform/SessionSecurityClient.swift` — `MacSessionSecurityClient` now
  injects a `CoordinatorPlatform` and the pure classifier takes an explicit
  `foregroundBundleIdentifier: String?`. The undocumented `CGSSessionScreenIsLocked` key's
  **absence no longer implies unlocked on its own** (the public session dictionary does not
  promise that key): a missing key is safe only when a nonempty, non-`com.apple.loginwindow`
  frontmost bundle identifier corroborates a usable logged-in session. Key present-and-true,
  present-and-malformed, nil/empty/loginwindow foreground, off-console, login-not-done, and
  missing/malformed dictionaries all remain unsafe (fail-closed). A present-and-`false` key is
  the system's explicit "not locked" signal and stays safe without the foreground fallback.
- `Sources/Ducp/Platform/CoordinatorPlatform.swift` — added `foregroundBundleIdentifier:
  String?` to the platform boundary; `AppKitCoordinatorPlatform` returns
  `NSWorkspace.shared.frontmostApplication?.bundleIdentifier`. All system API access (session
  dictionary + `NSWorkspace`) stays inside platform abstractions.
- `Sources/Ducp/Core/ActionEligibility.swift` — new `RuntimeActionPermit` (`@unchecked
  Sendable`, `NSLock`-protected active flag; thread-safe across the coordinator's main-actor
  writes and the copy controller's nonisolated async reads). `ActionEligibilityChecker.isEligible`
  now requires `permit.isActive` in addition to permissions / secure input / session security.
- `Sources/Ducp/Features/DucpCoordinator.swift` — the coordinator stores the permit, opens it
  **only after `monitor.start` succeeds**, and closes it **before stop/reset** (first line of
  `stopMonitor`). Every async copy captures `monitorGeneration` at dispatch; a pre-dispatch
  guard drops stale queued copies (so a queued gen-1 task cannot issue `Cmd+C` after
  disable/re-enable even though the new monitor's permit is open again), and a post-await guard
  ignores results from non-current generations (no arming, no fail-close on the fresh monitor).
- `Sources/Ducp/App/AppDelegate.swift` — production assembly creates one shared
  `RuntimeActionPermit`, passed to both the coordinator and the `ActionEligibilityChecker` that
  copy/paste controllers share, so the coordinator's active/closed state is the controllers'
  final boundary.
- `Tests/DucpTests/SessionSecurityClientTests.swift` — classifier tests updated to the new
  signature; +2 tests for the foreground fallback (missing-key-without-valid-foreground is
  unsafe; missing-key-with-valid-foreground is safe).
- `Tests/DucpTests/TestDoubles.swift` — `FakeCoordinatorPlatform` gains
  `foregroundBundleIdentifier`; new `GatedCopyController` (continuation-held fake, released
  deterministically by the test; no sleeps).
- `Tests/DucpTests/DucpCoordinatorTests.swift` — +3 tests: permit lifecycle, stale-queued copy
  not dispatched after disable/re-enable, stale-held copy result ignored after disable/re-enable
  (verified by asserting the next double-click does not paste).
- `Tests/DucpTests/SelectionCopyControllerTests.swift` — +1 test: the production boundary
  (real `ActionEligibilityChecker` + closed permit) returns `.unavailable` and posts nothing.

## Findings Addressed

1. **HIGH — absent lock key treated as unlocked.** `MacSessionSecurityClient` now treats the
   missing private lock key as **unknown** and requires a nonempty non-`com.apple.loginwindow`
   frontmost bundle identifier from the injected platform boundary before calling the session
   safe. This preserves a normal logged-in unlocked session (real frontmost app) while failing
   closed on login-window / no-GUI / unknown states. All system APIs (`CGSessionCopyCurrentDictionary`,
   `NSWorkspace.shared.frontmostApplication`) live in platform implementations.
2. **MEDIUM — async copy not tied to its monitor generation.** Each async copy is bound to the
   `monitorGeneration` that created it; pre-dispatch and post-await guards drop stale work, so
   an old pending copy neither posts nor changes a freshly enabled monitor. A thread-safe
   `RuntimeActionPermit` controlled by the coordinator (closed before stop/reset, opened only
   after start succeeds) is included in the shared production eligibility boundary, so queued /
   in-flight operations cannot issue `Cmd+C`/`Cmd+V` while the monitor is inactive. AppDelegate
   shares one permit across coordinator and controllers.

## RED / GREEN

- **RED**: `swift test --filter SessionSecurityClientTests --filter DucpCoordinatorTests
  --filter SelectionCopyControllerTests` failed to compile — **79 errors** (new
  `RuntimeActionPermit`, `permit:` init argument, and `isUnsafeSession(_:foregroundBundleIdentifier:)`
  signature did not yet exist), blocking all new/updated test cases.
- **GREEN (focused)**: the same three filters — **59/59 pass** (SessionSecurity 8,
  DucpCoordinator 33, SelectionCopy 10, PasteController 8). New tests individually confirmed:
  `testRuntimePermitClosedOnDisableAndReopenedOnStart`, `testStaleQueuedCopyDoesNotDispatchAfterDisableReenable`,
  `testStaleHeldCopyResultIgnoredAfterDisableReenable`, `testCopyBoundaryHonorsRuntimePermit`,
  `testMissingLockKeyWithoutValidForegroundIsUnsafe`, `testMissingLockKeyWithValidForegroundIsSafe`.
- **GREEN (full)**: `swift test` — **160/160 pass** (154 pre-existing + 6 new: +2 session
  security, +3 coordinator, +1 copy controller), `swift build` — **PASS, 0 warnings**,
  `git diff --check` — clean. The brief's two verbatim enable/disable tests pass unchanged.

## Commands

- `swift build` — Build complete, no warnings.
- `swift test --filter SessionSecurityClientTests --filter DucpCoordinatorTests --filter SelectionCopyControllerTests` — 59/59 pass.
- `swift test` — 160/160 pass.
- `git diff --check` — clean.

## Concerns

- **Present-and-`false` lock key stays safe without the foreground fallback.** The finding
  enumerates exactly which conditions must be unsafe and does not include a present-`false`
  key; that is the system's explicit "not locked" signal, so the foreground corroboration is
  only required for the unknown (key-absent) case. This is the literal reading of the finding.
- **The permit is a boolean active flag, re-opened on re-enable.** It closes the "monitor
  inactive" window for queued/in-flight operations; the "stale queued copy after re-enable"
  race is closed by the coordinator's **pre-dispatch generation guard** (a gen-1 task is dropped
  before reaching the controller even though the gen-3 permit is open). Both mechanisms are
  required; the generation guards are the primary stale-isolation control.
- **`NSWorkspace.shared.frontmostApplication` is read from the copy controller's nonisolated
  async context** (via the shared eligibility checker). `NSWorkspace` is documented thread-safe,
  and the eligibility checker already called `isUnsafeSession` from that context before this
  round; this adds no new concurrency surface beyond the platform's `NSLock`-free read.
- **`monitorGeneration` remains `nonisolated(unsafe)`** — sound because all reads/writes happen
  on the main actor (or the tap callback's main thread), a single serialization domain.
- **`ActionEligibilityChecker` default permit is a fresh inactive instance** — a direct
  construction without an explicit permit is fail-closed (ineligible), which is the safe default.
- **Deterministic, sleep-free stale tests**: `GatedCopyController` holds continuations and
  releases them on explicit `releasePending()`; queued-task ordering is controlled by not
  yielding the main actor between dispatch and disable/re-enable. No `sleep` anywhere.
- The brief's two verbatim enable/disable tests still pass with the explicit
  `sessionSecurity: FakeSessionSecurity(isUnsafeSession: false)` required since round 1; no
  assertion changed.

---

# Task 7 Fix Round 4

## Status

Both open HIGH findings are addressed with typed platform state and a generation-bound
production copy boundary. Focused and full suites pass, the build is clean, and `git diff
--check` is clean.

## Commit

- `bdc5690` `fix: bind copy authorization to monitor generation`

## Files

- `Sources/Ducp/Platform/CoordinatorPlatform.swift` — replaces the raw foreground bundle
  string with platform-owned `ForegroundApplicationState`; only a nonempty, non-loginwindow
  actual bundle identifier becomes `.verifiedUserApplication`, while loginwindow and missing /
  empty values become non-safe states.
- `Sources/Ducp/Platform/SessionSecurityClient.swift` — pure classification now accepts the
  typed enum and permits a missing private lock key only for `.verifiedUserApplication`; all
  dictionary failures, malformed values, and non-verified foreground states fail closed.
- `Sources/Ducp/Core/ActionEligibility.swift` — replaces the reopenable boolean permit with a
  lock-protected active generation; `ActionEligibilityChecker.isEligible(for:)` atomically
  validates an optional expected generation while preserving the legacy non-generation path.
- `Sources/Ducp/Features/SelectionCopyController.swift` — adds the refined
  `GenerationBoundSelectionCopying` overload. The final eligibility check immediately before
  `postCopy()` receives the expected monitor generation; `copySelection(strategy:)` remains
  unchanged for existing fakes and ordinary callers.
- `Sources/Ducp/Features/DucpCoordinator.swift` — opens the permit only after successful
  `monitor.start`, closes it before stop/reset, and dispatches production controllers through
  the generation-aware overload while retaining legacy fake compatibility.
- `Tests/DucpTests/{SessionSecurityClientTests,SelectionCopyControllerTests,DucpCoordinatorTests,TestDoubles}.swift`
  — covers all foreground enum cases, old-generation rejection without Cmd+C,
  current-generation copy success, and coordinator selection of the generation-aware path.

## Findings Addressed

1. **HIGH — raw foreground string crossing the safety boundary.** The platform adapter now
   owns classification of frontmost application identity. The pure session classifier has no
   arbitrary string input and tests `.verifiedUserApplication`, `.loginWindow`, and
   `.unavailable` for the missing-lock-key path, plus all existing malformed session cases.
2. **HIGH — stale copy can use a reopened boolean permit.** The permit now carries the active
   monitor generation. The coordinator supplies that generation to the production copy
   controller, whose final boundary check rejects an old generation even after a new monitor
   opens. Current-generation copy remains allowed; legacy `SelectionCopying` fakes retain their
   exact API and coordinator generation guards.

## RED / GREEN

- **RED**: focused session, copy-controller, and coordinator test builds failed before the
  implementation with the expected missing `ForegroundApplicationState`, generation permit
  (`open` / `isOpen`), refined copy protocol, and `expectedGeneration` overload errors.
- **GREEN (focused)**: `swift test --filter SessionSecurityClientTests` — **8/8 pass**;
  `swift test --filter SelectionCopyControllerTests` — **12/12 pass**;
  `swift test --filter DucpCoordinatorTests` — **34/34 pass**.
- **GREEN (full)**: `swift test` — **163/163 pass**; `swift build` — **PASS**;
  `git diff --check` — clean.

## Concerns

- No remaining concerns within the two scoped re-review findings. The legacy copy API remains
  protected by coordinator pre/post generation guards and the production controller uses the
  refined generation-aware final check.

# Task 7 Fix Round 5

## Status

Both final scoped HIGH safety defects are addressed. Production foreground classification now
requires a live regular `NSRunningApplication` with a positive PID and nonempty non-loginwindow
bundle identifier before returning `.verifiedUserApplication`. The shared production action
boundary now validates generation and dynamic safety state while holding the permit lock through
the synchronous keyboard action; stop/re-enable therefore linearizes before or after the action.

## Files

- `Sources/Ducp/Platform/CoordinatorPlatform.swift` — adds a pure typed running-application
  snapshot mapper and derives it from `NSWorkspace.shared.frontmostApplication`, rejecting
  terminated, nonpositive-PID, accessory, prohibited, unknown-policy, nil, and empty-identifier
  applications while retaining `.loginWindow` as a distinct fail-closed state.
- `Sources/Ducp/Core/ActionEligibility.swift` — adds `executeIfEligible`, implemented by the
  production checker through a permit operation that holds synchronization across generation /
  safety validation and the action closure; compatibility defaults preserve existing test doubles.
- `Sources/Ducp/Features/SelectionCopyController.swift` — uses the atomic operation at the exact
  generated Cmd+C boundary and keeps keyboard-event failures mapped to `.unavailable`.
- `Sources/Ducp/Features/PasteController.swift` — uses the analogous operation for Cmd+V while
  preserving thrown keyboard-event errors.
- `Tests/DucpTests/PlatformAdapterTests.swift` — pure mapper coverage for regular, accessory,
  prohibited, terminated, nonpositive PID, nil, empty, and loginwindow cases.
- `Tests/DucpTests/SelectionCopyControllerTests.swift` — deterministic poster-boundary coverage
  for an in-progress permitted post, lifecycle waiting, and old-generation rejection after
  re-enable.
- `Tests/DucpTests/PasteControllerTests.swift` — confirms thrown keyboard errors survive the
  eligibility boundary on confirmation.

## RED / GREEN

- **RED**: `swift test --filter PlatformAdapterTests --filter SelectionCopyControllerTests
  --filter PasteControllerTests` failed to compile before production changes with the expected
  missing running-application snapshot / mapper types and mapper method. The initial harness
  pass also exposed and fixed only Swift 6 test syntax/concurrency issues before rerunning RED.
- **GREEN (focused)**: the same command — **38/38 pass** with no warnings.
- **GREEN (full)**: `swift test` — **171/171 pass**; `swift build` — **PASS, 0 warnings**;
  `git diff --check` — clean.

## Concerns

- The permit lock intentionally spans the synchronous keyboard-post call so an external
  stop/reset waits for an admitted post to finish. The deterministic test coordinates lifecycle
  from outside the poster call, avoiding self-deadlock while exercising the required ordering.
- `.loginWindow` remains distinct from `.unavailable` for the typed platform boundary, but both
  fail closed through session-security classification; no unverified application reaches
  `.verifiedUserApplication`.

# Final Review Fix Wave

## Status

The single consolidated final-review wave addresses all eight reported findings without an
unrelated refactor.

- `SelectionCopyController` now checks generation-bound eligibility before every clipboard read
  and before rewrite; polling distinguishes `.notCopied` from `.unavailable`, and clipboard
  races preserve the replacement payload without arming the next paste.
- AX secure-focus detection now uses `secure`, `notSecure`, and `unknown`; trust, focus-element,
  and subrole failures are unknown and fail closed in both the checker and coordinator.
- Coordinator copy, immediate-paste, confirmation, and cancel gates fail closed; confirmation
  resolution resets transient gesture history. Copy dispatch has the production 150ms ordering
  barrier with zero-delay injection in tests.
- `CGEventFlags` mapping lives in the platform event-monitor adapter; the plan checkboxes and
  design/README timing wording are synchronized. The manual TCC matrix remains pending.

## RED / GREEN

- **RED**: focused review-regression build failed before implementation on the missing secure
  focus state/classifier, coordinator delay/reset APIs, adapter mapping location, and changed
  fail-closed expectations.
- **GREEN (focused)**: `swift test --filter SelectionCopyControllerTests --filter
  DucpCoordinatorTests --filter PlatformAdapterTests --filter GestureClassifierTests` — **96/96
  pass**.
- **GREEN (full)**: `swift test` — **179/179 pass**; `swift build -c release` — **PASS**;
  `git diff --check` — clean.

## Concern

The automated verification is complete, but Task 8’s authorized app launch, TCC grant, and
manual TextEdit/Safari/Finder/Preview matrix remain explicitly pending in the implementation
plan.

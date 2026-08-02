# Task 2 report: Finder Folder Platform Service

## Status

DONE

## Commit

- `a38a367 feat: add Finder folder actions`

## Implementation

- Added injectable Finder folder, Terminal-opening, and path-clipboard protocol boundaries with typed Finder errors.
- Added macOS adapters: foreground Finder validation plus AppleScript folder lookup, Terminal.app folder opening, and POSIX-path clipboard writing.
- Added main-actor `FinderFolderActions` state that caches only the latest successful directory, clears it on every failed refresh, and publishes short Chinese result messages.
- Added focused action tests for refresh, cache clearing, cached-folder actions, and the no-folder no-op path.

## TDD evidence

### Red

Command:

```sh
swift test --filter FinderFolderActionsTests
```

Result: failed as expected during test compilation because `FinderFolderProviding`, `FinderFolderError`, `TerminalOpening`, `PathClipboardWriting`, and `FinderFolderActions` did not yet exist.

### Green

Command:

```sh
swift test --filter FinderFolderActionsTests
```

Result: passed. `FinderFolderActionsTests` executed 5 tests with 0 failures.

### Platform build

Command:

```sh
swift build
```

Result: passed. The final build completed successfully without diagnostics.

## Final verification

```sh
swift test --filter FinderFolderActionsTests
swift build
```

Result: focused suite passed 5/5; final debug build passed.

## Concerns

None.

## Review-fix report (2026-08-02)

### Findings addressed

- `MacFinderFolderProvider` now validates both directory type and readability. An unreadable directory maps to the existing `.unavailable` error.
- `TerminalOpening` is now a main-actor `async throws` boundary. `MacTerminalOpener` bridges the `NSWorkspace.open` completion and maps callback failures, including a nil application without an error, to `.unavailable`; `FinderFolderActions.openTerminal()` awaits the result before publishing success.
- `FinderFolderActionsTests` now verifies the provider call count stays at one after refresh while the provider result changes, both actions use the original cached URL, action-level Terminal failures publish the failure message, and the production Terminal adapter maps an `NSWorkspace` completion error.

### TDD evidence

The first regression-test run failed during compilation against the old synchronous `TerminalOpening` protocol and missing provider validation helper, confirming the new contracts were not already covered.

### Final verification

```sh
swift test --filter FinderFolderActionsTests
```

Result: passed; `FinderFolderActionsTests` executed 9 tests with 0 failures.

```sh
swift build
```

Result: passed; the debug build completed without diagnostics.

```sh
git diff --check -- Sources/Ducp/Platform/FinderFolderClient.swift Sources/Ducp/Features/FinderFolderActions.swift Tests/DucpTests/FinderFolderActionsTests.swift
```

Result: passed with no whitespace errors.

### API note

The injectable Terminal boundary could not remain synchronous without reporting success before the asynchronous `NSWorkspace` result was known. The action method is therefore async; no existing production caller in the repository required an update.

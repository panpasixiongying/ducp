# ducp Design Principles

## Native first

macOS uses SwiftUI/AppKit; Windows uses Rust, Microsoft's `windows` crate, and native Win32. The platforms share interaction rules and safety boundaries without forcing one cross-platform UI. A menu-bar or tray entry is the smallest predictable surface for a long-running utility.

## Low interruption for repeated work

ducp intervenes only after an explicit action: drag-selection, a double-click, a Shift-double-click, a history-row click, or a folder command. When the menu is closed, the clipboard-history shortcut is not global and cannot change normal typing in another application.

## Determinism over guessing

Key-content mode uses local rules for URLs, key/value pairs, email addresses, phone numbers, code blocks, lists, and table values. It does not call AI or a network service, and it never forces images, files, or unknown formats into text. Users can always choose the entire selection.

## Privacy by default

Clipboard history is off by default. When enabled, it records non-empty plain text in memory and clears it on exit. Paths, clipboard contents, logs, and telemetry are never uploaded or stored in the history settings file. Settings contain only preferences such as switches, limits, actions, and shortcuts.

## Fail closed

Secure input, password controls, the lock screen, secure desktops, inactive sessions, and higher-integrity targets reject simulated keyboard events. ducp checks permissions and safety again before each action; failure sends no extra key and does not overwrite the clipboard, while original input continues.

## Clear platform boundaries

Finder/Explorer actions read only the current foreground folder and never substitute a stale cached path. Terminal/Windows Terminal is used first, with PowerShell as the Windows fallback. The Windows client remains a portable single executable with no installer, service, startup entry, or administrator dependency.

## Verifiable releases

CI publishes only the explicitly supported macOS arm64 DMG and Windows x64 EXE. Other architectures remain local-build targets rather than receiving unverified compatibility promises. Public builds are unsigned by default, with Gatekeeper, SmartScreen, and privacy-permission requirements documented.

## Noncommercial boundary

Source code uses PolyForm Noncommercial 1.0.0 and documentation uses CC BY-NC 4.0. Individuals and noncommercial organizations may use, study, modify, and redistribute the project; commercial use is excluded. Dependencies keep their own licenses, and the ducp name and branding are not automatically licensed by the source-code license.

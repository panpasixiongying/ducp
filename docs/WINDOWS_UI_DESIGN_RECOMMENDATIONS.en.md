# Windows UI Design Recommendations

Status: discussion draft, not implemented.

This document covers the current Rust + Microsoft `windows` crate + native Win32 Windows client. It defines a direction for making ducp feel like a stable Windows resident utility instead of a stack of temporary system buttons.

## 1. Goals and boundaries

- Keep native Win32 and the single-file portable EXE; do not add a second UI framework.
- Keep the tray entry and the safety boundary that prevents input changes while the menu is closed.
- Let users understand the enabled state, the next action, and temporarily unavailable actions at a glance.
- Support Windows 10 22H2 and Windows 11 x64; the layout must survive 100%, 125%, and 150% display scaling.
- Follow the system light/dark theme without maintaining a separate theme system.
- Do not show a CMD window during normal startup; use a native error surface when startup fails.

Out of scope for this pass: Electron, Tauri, egui, or iced; rewriting clipboard/input cores; network, logging, or telemetry.

## 2. Current problems

The current tray window stacks 14 default `BUTTON` controls at fixed coordinates. This causes five visible problems:

1. There is no hierarchy: the enable switch, paste mode, text strategy, and folder actions look equally important.
2. Default button styling and fixed coordinates look like a temporary debug panel rather than a product surface.
3. There is no clear current status, unavailable reason, or operation feedback.
4. Fixed dimensions do not scale with DPI, so font, spacing, and hit targets are unstable across displays.
5. A Windows binary defaults to the Console subsystem, which creates an extra CMD window on launch.

## 3. Recommended direction

Use a compact, native Windows 11-style tray panel: keep Win32 controls and the message loop, but reorganize the hierarchy and add light custom drawing for the header, group surfaces, selected states, and error state.

The window should be a temporary tray panel, not a document window:

- Use `WS_POPUP` + `WS_EX_TOOLWINDOW` so it does not create a second taskbar application.
- Show it near the tray icon; close it when it loses focus, except for the history and About windows.
- Use roughly 380-420 DIP width and calculate height from content instead of forcing 14 fixed buttons into one rectangle.
- Use Segoe UI; controls should be at least 32 DIP high and primary hit targets at least 36 DIP.
- Use a white main surface, light gray group surfaces, and the system accent color in light mode; use system dark window colors with the same accent in dark mode.
- Avoid large gradients, decorative illustrations, or nested cards that slow down scanning.

## 4. Information architecture

Recommended panel order:

```text
ducp                                      [runtime status]
Copy and paste
  Enable ducp                             [switch]
  Trigger             [Next double-click] [Shift double-click]
  Paste action              [Immediate] [Confirm]

Text handling
  Selection strategy        [Key content] [Entire selection]

Clipboard history
  Keep history in memory                   [switch]
  Option/Alt + V                           [view history]
  Custom shortcut                          [record]

Current Explorer folder
  /current path...                         [copy path]
  [Open terminal here]

Footer: [About ducp]                       [Quit]
```

Rules:

- The header shows only the product name, runtime state, and a short explanation such as “Enabled”, “Waiting for permission”, or “Disabled”.
- Use switches for binary settings, radio/segmented controls for mutually exclusive choices, and buttons for immediate actions.
- When no Explorer folder is available, disable folder actions and show the reason in the path area rather than waiting for a failed click.
- Shortcut recording enters an explicit state: “Press a modifier combination; Esc cancels.” Restore the summary when complete.
- Keep Quit in the footer with enough separation from primary actions to prevent accidental activation.

## 5. States and feedback

The panel should cover at least these states:

- **Enabled**: accent-colored switch, status indicator, and “copy after selection” explanation.
- **Disabled**: neutral status without hiding other settings.
- **Permission missing**: readable reason and an “Open settings” action; no CMD and no logs.
- **Unavailable foreground window**: folder section says “Open an Explorer folder first”.
- **Empty history**: one empty-state row instead of blank buttons.
- **Recording shortcut**: freeze other shortcut settings, emphasize the recording prompt, and let Esc cancel.
- **Operation error**: one bottom error strip that keeps current selections and avoids repeated modal dialogs.

Feedback must not expose clipboard text, file paths, or sensitive permission details beyond what the user needs to act.

## 6. Startup without CMD

The Windows executable should declare the Windows subsystem:

```rust
#![windows_subsystem = "windows"]
```

The entry point must not rely on `eprintln!` for startup errors. On failure, show a short native `MessageBoxW` message with the next action; on normal startup, do not create a console window. The build script and Release ZIP continue to provide one `ducp.exe` without a launcher.

This changes only the window subsystem. It does not weaken the fail-closed behavior for permissions, secure desktops, locked sessions, or higher-integrity targets.

## 7. Technical decomposition

Split the current `popup_window.rs` responsibilities into focused pieces:

- `PopupWindow`: lifecycle, placement, closing, and message dispatch.
- `PopupLayout`: DPI-scaled regions and control positions.
- `PopupControls`: handles, fonts, icons, and state refresh.
- `PopupPainter`: lightweight drawing for header, group surfaces, and status strips.
- `PopupEvent`: continue sending user actions to `AppState`; keep business rules out of drawing code.

Keep control handles in one place and update state through one refresh entry point. Prefer system colors, high-contrast behavior, and system font settings over hard-coded visual values.

## 8. Acceptance criteria

Before and after implementation, verify:

1. Windows 10 22H2 and Windows 11 x64 launch without a CMD window.
2. At 100%, 125%, and 150% scaling, titles, groups, labels, and hit targets do not overlap or clip.
3. Enable, trigger, paste action, text strategy, history, and shortcut recording are available from the same panel.
4. After the menu closes, Alt+V and custom shortcuts do not affect normal typing in other applications.
5. When Explorer has no usable folder, folder actions are disabled with a clear explanation.
6. Text and state remain readable in light, dark, and high-contrast modes.
7. Release builds remain a portable single EXE, with Rust tests, Clippy, and SHA-256 verification passing.

## 9. Decisions to discuss

- Should the first implementation include custom dark-mode drawing, or start with a reorganized system-control layout?
- Should clicking the runtime status open the relevant permission settings?
- Should history remain a separate window, or expand into a scrollable region inside the main panel?
- Should a future Base64 encoder/decoder be a separate window opened from a “Tools” entry in the main panel?

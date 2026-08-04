# ducp English README

`ducp` is a native menu-bar copy utility. Drag to select text and release; ducp asks the source application to perform its standard copy action. The next double-click, or a Shift-double-click, can then paste the current clipboard into the target application.

It uses no AI, network service, telemetry, or cloud sync. Key-content extraction is deterministic and local. Optional clipboard history stays in process memory.

## Current builds

Windows UI discussion draft: [Chinese recommendations](docs/WINDOWS_UI_DESIGN_RECOMMENDATIONS.zh-CN.md) | [English](docs/WINDOWS_UI_DESIGN_RECOMMENDATIONS.en.md)
macOS Base64 tool: [design document](docs/MACOS_BASE64_CODEC_DESIGN.zh-CN.md) | [user guide](docs/USER_GUIDE.en.md#base64-codec)

| Platform | Prebuilt file | Requirement |
| --- | --- | --- |
| macOS | `ducp-macos-arm64.dmg` | macOS 14+, Apple Silicon |
| Windows | `ducp-windows-x64.zip` | Windows 10 22H2/11, x64 |

Downloads:

- [macOS Apple Silicon DMG](https://github.com/panpasixiongying/ducp/releases/latest/download/ducp-macos-arm64.dmg)
- [Windows 10/11 x64 ZIP](https://github.com/panpasixiongying/ducp/releases/latest/download/ducp-windows-x64.zip)

Intel Macs, Windows ARM, and 32-bit Windows are not included in the hosted prebuilds. Build those targets locally as described in [`docs/BUILDING.md`](docs/BUILDING.md).

The prebuilt files are unsigned by default. macOS may show a developer-verification warning and Windows may show a SmartScreen warning. Neither warning means that administrator privileges are required.

## Install and first launch

### macOS

1. Open the DMG and drag `ducp.app` to Applications.
2. Launch `ducp` and open its menu-bar menu.
3. In System Settings > Privacy & Security, allow `ducp` under Accessibility and Input Monitoring.
4. The first Finder action may request Automation permission; allow ducp to control Finder.

Permissions must belong to `ducp.app`. Do not launch `.build/release/Ducp` directly, or macOS may attach permissions to a temporary executable instead of the distributed app.

### Windows

1. Extract `ducp-windows-x64.zip`.
2. Run `ducp.exe` directly. There is no installer, service, administrator requirement, or startup registry entry.
3. If SmartScreen warns, verify that the file came from this project's Release; public builds are not Authenticode-signed.

## Core workflow

### Selection copy and paste

1. Drag-select text in an application that supports the standard text commands.
2. ducp waits briefly for the source application to finish the selection, then sends standard `Cmd+C` (`Ctrl+C` on Windows).
3. In “next double-click” mode, the next double-click within 60 seconds of a successful copy requests paste. The first click remains with the target application; ducp uses the second click.
4. In “Shift + double-click” mode, hold Shift and double-click whenever you want to request paste.
5. Choose immediate paste or confirmation paste. Confirmation mode shows a small control and sends the standard paste command only after you confirm.

The source and target applications must support standard copy/paste. Password fields, secure input, the lock screen, secure desktops, and higher-integrity target windows fail closed while original input continues normally.

### Text strategy

- **Key content**: deterministic local extraction of URLs, key/value pairs, email addresses, phone numbers, code blocks, lists, and table values from plain text.
- **Entire selection**: keep the complete plain-text selection supplied by the source application.

Images, files, PDFs, attachments, HTML-only payloads, and unknown clipboard formats are never forcibly rewritten.

### Finder and Explorer actions

Open the target folder in Finder or Explorer, then open the ducp menu:

- **Open terminal here**: Terminal on macOS; Windows Terminal on Windows when available, otherwise PowerShell.
- **Copy folder path**: copy the current foreground folder path without reading the selected file.

The buttons are enabled only when Finder/Explorer is the foreground application and a readable folder window is available.

### Clipboard history

History is off by default. When enabled, it records non-empty plain text after the enable-time clipboard sequence, keeps 20 items by default (1-100), and moves duplicates to the top.

- macOS default shortcut: `Option+V`
- Windows default shortcut: `Alt+V`
- The shortcut only works while the ducp menu window is open and active; normal typing in other applications is unaffected.
- Clicking a history row immediately copies it and closes the panel.
- Images, files, attachments, and empty values are ignored.
- Turning history off, quitting, or restarting clears it; history is never written to disk.

You can record a custom shortcut in the menu. It must include Option/Alt, Command/Ctrl, Shift, or Win.

## Privacy and security

- No network, AI service, telemetry, or cloud sync.
- Clipboard text history exists only in process memory; settings never contain history text.
- macOS settings use system preferences; Windows settings are stored at `%APPDATA%\\ducp\\settings.json`.
- Secure input, password controls, the lock screen, secure desktops, inactive sessions, and higher-integrity targets block simulated keyboard events.
- Permissions are checked again before copy and paste. On failure, ducp sends no extra keyboard event and does not overwrite the clipboard.

## Build from source

```sh
swift test
./scripts/build-macos-app.sh
./scripts/build-macos-dmg.sh
```

Windows x64:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\build-windows.ps1
```

See [`docs/BUILDING.md`](docs/BUILDING.md) for other architectures and release details.

## License and author

Source code is licensed under [PolyForm Noncommercial 1.0.0](LICENSES/POLYFORM-NONCOMMERCIAL-1.0.0.txt), allowing personal and noncommercial use but prohibiting commercial use. Documentation is licensed under [CC BY-NC 4.0](LICENSES/CC-BY-NC-4.0.txt).

Author: `panpasixiongying`  ·  [GitHub repository](https://github.com/panpasixiongying/ducp)

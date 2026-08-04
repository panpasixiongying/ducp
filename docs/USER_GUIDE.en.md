# ducp User Guide

ducp is a menu-bar/tray utility. It does not open a conventional Dock or desktop window.

The current prebuilds target macOS 14+ Apple Silicon (arm64) and Windows 10 22H2/11 x64. Build other architectures from source.

## 1. Install

### macOS

Download `ducp-macos-arm64.dmg`, open it, and drag `ducp.app` to Applications. Launch it; the ducp icon appears in the menu bar.

Enable these permissions in System Settings:

1. Privacy & Security > Accessibility > ducp.
2. Privacy & Security > Input Monitoring > ducp.
3. For Finder actions, Privacy & Security > Automation > allow ducp to control Finder.

If the switch turns itself off, make sure the permission target is `/Applications/ducp.app`, not Terminal, a Swift executable, or an older app copy. Fully quit and relaunch ducp after changing permissions.

### Windows

Extract `ducp-windows-x64.zip` and run `ducp.exe`. It is portable: no installer, service, startup entry, or registry configuration is created. Settings are stored at `%APPDATA%\\ducp\\settings.json`.

## 2. First copy and paste

1. Open TextEdit, a browser, or another application with standard copy support.
2. Drag-select text and release the mouse.
3. Allow the source application to finish copying; ducp invokes the standard copy action.
4. In the “next double-click” mode, open the target application and double-click once to request paste.

The first click remains with the target application; ducp uses the second click as the paste trigger. For a paste that does not depend on the previous copy, select “Shift + double-click” and hold Shift while double-clicking.

Choose immediate paste or confirmation paste. In confirmation mode, inspect the small control near the pointer and click Paste explicitly.

## 3. Choose what to copy

“Key content” is useful for web pages, configuration, logs, and code. It applies local deterministic rules to plain text and may recognize:

- URLs and email addresses
- `key=value`-style lines
- phone numbers
- fenced code blocks
- list and table values

Choose “Entire selection” when original line breaks and all selected text must be retained. Images, files, PDFs, attachments, and unknown clipboard formats are never rewritten.

## 4. Finder/Explorer actions

Bring the target folder to the foreground in Finder or Explorer, then open the ducp menu:

- “Open terminal here” opens Terminal, Windows Terminal, or PowerShell in that directory.
- “Copy folder path” copies the current window directory, not the selected file path.

Disabled buttons mean Finder/Explorer is not foreground, no folder window is open, or the path cannot be read. ducp never substitutes a stale cached path.

## 5. Clipboard history

Enable clipboard history in the menu. ducp then records non-empty plain text after the current clipboard sequence. The default limit is 20 items and can be changed from 1 to 100.

Default shortcuts:

- macOS: `Option+V`
- Windows: `Alt+V`

The shortcut only works while the ducp menu window is open and active. When the menu is closed, `Option+V`/`Alt+V` is delivered normally to the current application. Clicking a history row copies it immediately and closes the panel.

History is not part of the settings file. Turning history off, quitting, or restarting clears it. Images, files, attachments, and empty values are ignored.

## 6. Base64 codec

Open the ducp menu and choose “Base64 codec” under “Tools”. The tool handles UTF-8 text only; it does not import files, images, or arbitrary binary data.

1. Select Encode or Decode.
2. Select Standard Base64 or URL-safe Base64. URL-safe replaces `+` and `/` with `-` and `_`.
3. Enter text in the input area, or click Read clipboard.
4. Click Execute and inspect the output area.
5. To write the result to the system clipboard, click Copy result explicitly; Execute never overwrites the clipboard by itself.

URL-safe encoding keeps `=` padding. Decoding accepts padded or unpadded input and ignores spaces, tabs, and line breaks copied into the text. Invalid characters, invalid padding, and decoded bytes that are not UTF-8 leave the input intact, clear the output, and do not write the clipboard.

Closing the tool page clears its in-memory input and output; nothing is written to disk.

## 7. Custom shortcuts

Choose “Record shortcut” in the menu and press the desired combination. At least one modifier is required; `Esc` cancels; an unmodified key is not saved.

## 8. Troubleshooting

### The switch will not stay on

macOS: check Accessibility, Input Monitoring, and any required Automation permission for the current `/Applications/ducp.app`. Secure input and the lock screen also disable the feature.

Windows: higher-integrity targets, the secure desktop, and password controls reject simulated keyboard events. Test in a normal window; do not run ducp as administrator to force it through a boundary.

### Selected text is not copied

Confirm that the source application supports standard `Cmd+C`/`Ctrl+C`, that the selection is not a password or secure-input field, and that the source has finished processing the selection. ducp does not rewrite unrecognized non-text payloads.

### Double-click does not paste

Confirm that ducp is enabled, the copy succeeded, and the 60-second next-click window has not expired. Try Shift-double-click. The target must support standard `Cmd+V`/`Ctrl+V`.

### Windows SmartScreen warning

Public builds are not Authenticode-signed. Verify the download URL and SHA-256 before deciding whether to run the file; administrator rights are not required.

## 9. Data boundary

ducp does not connect to the network, use AI, write logs, or send telemetry. Clipboard history exists only in memory. macOS privacy permissions and Windows security boundaries remain system-controlled; ducp does not bypass them.

Source code is licensed under [PolyForm Noncommercial 1.0.0](../LICENSES/POLYFORM-NONCOMMERCIAL-1.0.0.txt) and may not be used commercially. Documentation is licensed under [CC BY-NC 4.0](../LICENSES/CC-BY-NC-4.0.txt). Author: `panpasixiongying`; project: [GitHub](https://github.com/panpasixiongying/ducp).

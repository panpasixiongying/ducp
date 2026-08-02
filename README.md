# ducp

`ducp` 是面向 macOS 14+ 的原生菜单栏复制工具。拖拽选中文字后，它通过来源应用的标准 `Cmd+C` 自动复制；随后可用“下一次双击”或 `Shift` + 双击把当前剪贴板内容粘贴到目标应用。

第一版不使用 AI、网络、遥测，也不会把复制内容写入磁盘或偏好设置；可选的剪贴板历史只保存在内存中。Windows 客户端使用独立的 Rust/Win32 实现。

## 运行前提

- macOS 14 或更高版本。
- 完整 Xcode。此仓库已用 Xcode 26.6 验证。
- 必须通过 `.app` 包启动，macOS 才能把隐私权限归属到 `ducp`，不要直接运行 `.build/release/Ducp`。
- 在“系统设置 > 隐私与安全性”中为 `Ducp.app` 授予“辅助功能”和“输入监控”两项权限。

两项权限没有全部授予时，`ducp` 不会安装全局监听或生成复制、粘贴键盘事件。

## 从源码运行

```sh
swift test
./scripts/build-macos-app.sh
open .build/release/Ducp.app
```

应用启动后不显示 Dock 图标。通过菜单栏打开的界面可切换启用状态、粘贴触发方式、粘贴动作和文本策略。

`scripts/build-macos-app.sh` 会先构建 release 可执行文件，再创建带有 `CFBundleIdentifier=com.ducp.app` 和 `LSUIElement` 的 `Ducp.app`。默认优先使用本机的 `ducp Local Signing` 身份，没有该身份时才使用 ad-hoc 签名。

## 构建 DMG

```sh
./scripts/build-macos-dmg.sh
open .build/release/ducp-0.1.0-macos-arm64.dmg
```

脚本会把 `ducp.app` 和 `/Applications` 快捷方式放进 DMG，输出文件位于 `.build/release/`，架构后缀会根据实际构建结果自动生成。打开 DMG 后将 `ducp.app` 拖到 `Applications`，再首次启动并按提示授予“辅助功能”和“输入监控”权限。

本机签名或 ad-hoc 签名只适合当前 Mac 的测试，不能作为公开分发签名。向其他用户分发时，需要 Apple Developer 账号、`Developer ID Application` 证书和公证配置，例如：

```sh
export DUCP_SIGNING_IDENTITY='Developer ID Application: Your Name (TEAMID)'
export DUCP_NOTARY_PROFILE='ducp-notary'
DUCP_NOTARIZE=1 ./scripts/build-macos-dmg.sh
```

正式签名会自动启用 hardened runtime 和可信时间戳；`DUCP_NOTARIZE=1` 会使用 `xcrun notarytool` 提交 DMG，并将公证票据 stapling 到 DMG。DMG 无法替每台 Mac 自动授予隐私权限，其他用户仍需在各自的系统设置中允许 `ducp`。

## 使用方式

- 拖拽选中内容并松开鼠标后，`ducp` 会先留出来源应用完成选区处理的短暂延迟，再尝试执行标准 `Cmd+C`。
- “下一次双击”模式会在复制成功后的 60 秒内，将下一次双击用于粘贴；第一次点击仍交给目标应用，第二次点击被拦截。
- “Shift + 双击”模式不依赖此前复制，按住 `Shift` 双击即可尝试粘贴。
- 粘贴动作可选“立即粘贴”或“确认粘贴”。确认模式只会在点击“粘贴”后发送 `Cmd+V`。
- 文本策略可选“关键内容”或“完整选区”。关键内容仅对纯文本按本地确定性规则提取 URL、键值、邮箱、电话、代码块、列表和表格值；包含文件、图片、PDF、附件或未知格式的剪贴板绝不改写。

## Finder 操作

在 Finder 中打开目标文件夹后，打开 ducp 菜单栏窗口，使用“Finder 操作”区域的两个按钮：

- **在终端打开**：在系统 Terminal 中打开当前 Finder 窗口所在的文件夹。
- **复制文件夹路径**：把当前 Finder 窗口所在文件夹的 POSIX 路径复制到系统剪贴板。

菜单打开时会读取一次 Finder 状态：只有 Finder 是最前方应用且存在打开的窗口时，两个按钮才可用。ducp 通过 AppleScript 只读取最前面 Finder 窗口的当前文件夹；第一次使用任一按钮时，macOS 可能在“系统设置 > 隐私与安全性 > 自动化”中请求允许 `ducp` 控制 Finder。拒绝后按钮会停用并显示提示，需要在系统设置中允许后才能恢复。

## 剪贴板历史

- 默认关闭；开启后仅把剪贴板中的纯文本记录在内存中，默认保留 20 条，可在 1–100 之间调整。
- 默认快捷键为 `Option+V`，仅在 ducp 菜单栏窗口打开时生效；点击历史行会立即把该项复制到系统剪贴板，并关闭历史面板。
- 图片、文件、附件和空剪贴板内容不会进入历史。
- 关闭该功能、退出 ducp 或重启后，历史会被清空；开关与数量设置会持久化，剪贴板内容始终只保存在内存中，不会写入磁盘或偏好设置。

## 安全边界

- 安全输入、安全文本框、登录窗口和锁屏会使功能失败关闭，鼠标事件原样放行。
- 权限或安全状态在复制、粘贴前会再次校验；不满足条件时不会生成键盘事件，并会停止当前监听。
- 源应用与目标应用必须支持标准 `Cmd+C` / `Cmd+V`。
- 关键内容模式使用 `NSPasteboard.changeCount` 在写回前检查并发变更。macOS 没有原子条件写入 API，因此最后一次检查与写入之间仍存在极小的跨进程竞争窗口；检测到已发生的变更时会保留新剪贴板内容。

## Windows 版

Windows 客户端支持 Windows 10 22H2 和 Windows 11 x64，使用 Rust 与原生 Win32 托盘窗口。它是单文件便携程序，不需要管理员权限，不创建安装器、服务、注册表自启动项或网络连接。

在 Windows 开发机上构建：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\build-windows.ps1
```

脚本会运行格式检查、测试和 release 构建，并在 `dist\` 输出 `ducp.exe` 与 `ducp.exe.sha256`。分发时直接运行或复制这个 `ducp.exe` 即可，不需要安装步骤。设置保存在 `%APPDATA%\ducp\settings.json`；剪贴板历史默认关闭，只存在内存中，退出或重启后清空。

Windows 托盘菜单中的功能与 macOS 版对应：选区复制、下一次双击或 `Shift` + 双击粘贴、立即/确认粘贴、关键内容/全部选区、Explorer 当前文件夹终端和路径复制。Windows Terminal 可用时使用 `wt.exe`，否则回退到 PowerShell。`Alt+V` 只在 ducp 菜单窗口处于活动状态时打开历史面板，菜单关闭时不会影响其他程序的正常输入。

安全桌面、锁屏、非活动会话、密码控件或高完整性目标窗口会使操作 fail-closed；此时不发送模拟键盘事件，原应用输入继续传递。程序不保存剪贴板文本、路径、日志或遥测。

公开分发时建议对 `ducp.exe` 使用 Authenticode 代码签名。未签名文件可能触发 Windows SmartScreen 提示；这不代表程序需要管理员权限，也不会自动授予系统权限。

## 验证记录

2026-08-02 在 Xcode 26.6 环境完成：

- `swift test`：218 个 XCTest，0 失败。
- `swift build -c release`：成功。
- `./scripts/build-macos-dmg.sh`：因本环境缺少 `rg`，在最终格式检查处以 `127` 退出；DMG 已生成并通过 `hdiutil verify` 校验，格式和只读挂载内容也已用等价命令验证。

仍需在已授权的本机构建产物上完成手工验收：TextEdit、Safari、Finder、Preview 的选中与粘贴，两种双击触发方式、确认粘贴、完整选区与关键内容策略、密码框、安全输入、权限撤销、60 秒超时和多显示器确认控件位置。

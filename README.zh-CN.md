# ducp 中文说明

`ducp` 是一个原生菜单栏复制工具。拖拽选中文字后，ducp 调用来源应用的标准复制动作；随后下一次双击，或按住 Shift 双击，就可以把当前剪贴板内容粘贴到目标应用。

它不使用 AI、网络、遥测或云同步。关键内容提取完全使用本地确定性规则；可选的剪贴板历史只保存在内存中。

## 当前版本

Windows UI 讨论稿：[中文设计建议](docs/WINDOWS_UI_DESIGN_RECOMMENDATIONS.zh-CN.md) | [English](docs/WINDOWS_UI_DESIGN_RECOMMENDATIONS.en.md)
Windows 开发交接：[对齐 macOS 功能开发规格](docs/WINDOWS_MACOS_FEATURE_PARITY_SPEC.zh-CN.md)
macOS Base64 工具：[开发设计文档](docs/MACOS_BASE64_CODEC_DESIGN.zh-CN.md) | [用户教程](docs/USER_GUIDE.zh-CN.md#base64-编解码)

| 平台 | 预构建文件 | 要求 |
| --- | --- | --- |
| macOS | `ducp-macos-arm64.dmg` | macOS 14+，Apple Silicon |
| Windows | `ducp-windows-x64.zip` | Windows 10 22H2/11，x64 |

下载地址：

- [macOS Apple Silicon DMG](https://github.com/panpasixiongying/ducp/releases/latest/download/ducp-macos-arm64.dmg)
- [Windows 10/11 x64 ZIP](https://github.com/panpasixiongying/ducp/releases/latest/download/ducp-windows-x64.zip)

Intel Mac、Windows ARM 和 32 位 Windows 不在 GitHub Actions 预构建范围内，需要从源码构建，见[本地构建说明](docs/BUILDING.md)。

预构建文件默认未签名。macOS 可能显示开发者无法验证的提示；Windows 可能显示 SmartScreen 提示。这些提示不代表程序需要管理员权限。

## 安装与首次启动

### macOS

1. 打开 DMG，把 `ducp.app` 拖到“应用程序”。
2. 启动 `ducp`，打开菜单栏中的 ducp 菜单。
3. 在“系统设置 > 隐私与安全性”中允许 `ducp` 的“辅助功能”和“输入监控”。
4. 第一次使用 Finder 操作时，在“自动化”提示中允许 ducp 控制 Finder。

权限必须归属于 `ducp.app`。不要直接运行 `.build/release/Ducp`，否则系统可能把权限归给临时可执行文件。

### Windows

1. 解压 `ducp-windows-x64.zip`。
2. 直接运行 `ducp.exe`，不需要安装器、管理员权限、服务或注册表自启动项。
3. 如果 SmartScreen 显示警告，先确认文件来自本项目 Release；公开构建未使用 Authenticode 签名。

## 基本操作

### 选区复制与粘贴

1. 在支持标准文本操作的应用中拖拽选中内容并松开。
2. ducp 会等待来源应用完成选区处理，再发送标准 `Cmd+C`（Windows 为 `Ctrl+C`）。
3. “下一次双击”模式下，复制成功后的 60 秒内下一次双击会触发粘贴；第一次点击仍交给目标应用，第二次点击被 ducp 使用。
4. “Shift + 双击”模式不依赖之前是否刚刚复制，按住 Shift 双击即可尝试粘贴。
5. 粘贴动作可以选择“立即粘贴”或“确认后粘贴”。确认模式会显示小型确认控件，点击“粘贴”后才发送标准粘贴动作。

源应用和目标应用需要支持系统标准复制/粘贴。密码框、安全输入、锁屏、安全桌面或权限更高的窗口会安全失败，原始输入继续传递。

### 文本策略

- **关键内容**：仅对纯文本按本地规则提取 URL、键值、邮箱、电话、代码块、列表和表格值。
- **完整选区**：保留来源应用提供的完整纯文本选区。

图片、文件、PDF、附件、HTML-only 或未知格式不会被强制改写。

### Finder 与 Explorer 文件夹操作

在 Finder 或 Explorer 中打开目标文件夹，然后打开 ducp 菜单：

- **在终端打开**：macOS 使用 Terminal；Windows 优先使用 Windows Terminal，找不到时回退到 PowerShell。
- **复制文件夹路径**：把当前最前方文件夹的路径写入系统剪贴板，不读取选中的文件。

按钮只在当前最前方应用是 Finder/Explorer 且存在可读取的文件夹窗口时启用。

### 剪贴板历史

历史默认关闭。打开后，从开启时的剪贴板序号开始记录非空纯文本，默认保留 20 条，最多 100 条；重复内容会移动到顶部。

- macOS 默认快捷键：`Option+V`
- Windows 默认快捷键：`Alt+V`
- 快捷键只有在 ducp 菜单窗口打开且处于活动状态时才生效，不影响其他应用正常打字。
- 点击历史记录会立即复制该文本并关闭面板。
- 图片、文件、附件和空内容不会进入历史。
- 关闭历史、退出或重启后，历史立即清空，不写入磁盘。

快捷键可以在菜单中重新录入，但必须包含 Option/Alt、Command/Ctrl、Shift 或 Win 中至少一个修饰键。

## 隐私与安全

- 不联网、不使用 AI、不发送遥测、不写入云端。
- 剪贴板文本历史只存在进程内存；设置不包含历史文本。
- macOS 设置使用系统偏好；Windows 设置位于 `%APPDATA%\\ducp\\settings.json`。
- 安全输入、密码控件、锁屏、安全桌面、非活动会话和权限更高的目标窗口会阻止模拟键盘事件。
- 权限会在复制和粘贴前再次检查；失败时不发送额外键盘事件，也不覆盖剪贴板。

## 从源码构建

```sh
swift test
./scripts/build-macos-app.sh
./scripts/build-macos-dmg.sh
```

Windows x64：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\build-windows.ps1
```

详细说明见 [`docs/BUILDING.md`](docs/BUILDING.md)。

## 许可证与作者

源代码使用 [PolyForm Noncommercial 1.0.0](LICENSES/POLYFORM-NONCOMMERCIAL-1.0.0.txt)，允许个人和非商业使用，禁止商业使用。文档使用 [CC BY-NC 4.0](LICENSES/CC-BY-NC-4.0.txt)。

作者：`panpasixiongying`  ·  [GitHub 仓库](https://github.com/panpasixiongying/ducp)

# ducp Windows 版设计

日期：2026-08-02

状态：已完成交互确认，待用户审阅后制定实现计划

## 1. 决策摘要

Windows 版使用 Rust 和 Microsoft 官方 `windows` crate，采用原生 Win32 托盘窗口，不复用 Swift UI，也不引入跨平台桌面 UI 框架。

目标系统为 Windows 10 22H2 和 Windows 11，x64。第一版只发布便携式单文件 `ducp.exe`，不提供安装器，不要求管理员权限，不写注册表。用户设置保存到 `%APPDATA%\\ducp\\settings.json`，剪贴板文本历史永不写入磁盘。

Windows 版与 macOS 版保持功能镜像：选区复制、双击粘贴、确认粘贴、关键内容/完整选区、Explorer 文件夹操作、内存剪贴板历史和可自定义快捷键。macOS 的 `Option+V` 在 Windows 上对应 `Alt+V`，并且只在 ducp 托盘菜单窗口打开时生效。

## 2. 目标与非目标

### 2.1 目标

- 在 Windows 10 22H2 和 Windows 11 x64 上稳定运行。
- 使用托盘图标提供 ducp 的启用开关、设置、Explorer 操作和剪贴板历史入口。
- 选中文字后通过目标应用标准 `Ctrl+C` 复制；下一次双击或 `Shift` + 双击通过标准 `Ctrl+V` 粘贴。
- 支持立即粘贴和确认后粘贴，支持关键内容和完整选区策略。
- 在最前面的 Explorer 文件夹中打开 Windows Terminal；未安装 Windows Terminal 时回退到 PowerShell。
- 复制最前面的 Explorer 窗口当前目录的普通 Windows 路径。
- 剪贴板历史默认关闭，只记录启用后的非空纯文本，默认 20 条，可设置 1 到 100 条。
- 默认 `Alt+V` 和用户自定义快捷键只在 ducp 菜单窗口打开时生效。
- 失败时保持原应用输入和剪贴板不变，不发送无法确认来源的额外键盘事件。

### 2.2 非目标

- 不做 Windows 安装器、自动更新、开机启动注册或系统服务。
- 不要求用户以管理员身份运行，也不尝试绕过 UAC、UIPI 或安全桌面限制。
- 不记录图片、文件、附件、HTML-only 或其他非文本剪贴板载荷。
- 不把剪贴板文本历史写入 `%APPDATA%`、日志、网络、遥测或云端。
- 不使用 AI、网络服务或云同步。
- 不注册全局 `Alt+V` 快捷键；菜单关闭时该组合键完全交给当前应用。
- 不实现 Explorer 右键扩展、Shell extension、Windows Store 版本或 ARM64 版本。

## 3. 用户交互

### 3.1 托盘窗口

托盘图标点击后打开固定尺寸的原生 Win32 窗口，界面使用中文，包含：

- `启用 ducp` 开关。
- 粘贴触发：下一次双击、`Shift` + 双击。
- 粘贴动作：立即粘贴、确认后粘贴。
- 文本策略：关键内容、完整选区。
- `Explorer 操作` 区域。
- `剪贴板历史` 入口和历史数量设置。
- `录入快捷键` 控件。
- 退出按钮。

菜单窗口打开时刷新 Explorer 状态，并安装一个仅属于该窗口的键盘处理器。窗口关闭、失去活动状态或 ducp 退出时移除处理器。鼠标点击历史入口与 `Alt+V` 执行相同的打开动作。

### 3.2 Explorer 操作

用户先在 Explorer 中打开目标文件夹，再打开 ducp 托盘窗口。

- `在此处打开终端`：优先执行 `wt.exe -d <folder>`；找不到 Windows Terminal 时，用 PowerShell 以该目录作为工作目录启动。
- `复制文件夹路径`：复制普通路径，例如 `C:\\Users\\用户名\\Documents`。

只有当前最前面的应用是 Explorer、存在可读取的文件夹窗口且能解析出目录路径时，按钮才启用。按钮使用 Explorer 当前显示的目录，不读取当前选中的文件或文件夹。Explorer 不满足条件时，按钮禁用并显示明确提示。

### 3.3 剪贴板历史

历史默认关闭。开启后，从启用时的当前剪贴板序号之后开始记录；启用前的内容不会追加入历史。

- 只记录非空 Unicode 纯文本。
- 图片、文件、附件、HTML-only 和未知格式忽略。
- 相同文本再次出现时移动到顶部，不重复保存。
- 默认 20 条，允许设置 1 到 100 条。
- 历史面板按最新到最旧显示。
- 点击记录立即写回系统剪贴板并关闭历史面板。
- 关闭开关、退出程序或重新启动后历史清空。

### 3.4 快捷键录入

默认快捷键为 `Alt+V`。用户点击 `录入快捷键` 后，窗口捕获下一次按键：

- 必须包含 Alt、Ctrl、Shift 或 Win 中至少一个修饰键。
- `Esc` 取消录入。
- 不带修饰键的按键被消费但不保存，录入状态继续等待。
- 保存物理虚拟键码、稳定的应用内 modifier bits 和显示标签。
- 快捷键匹配只发生在 ducp 托盘窗口活动期间，不使用 `RegisterHotKey` 或新的全局事件钩子。

## 4. Rust 工程结构

Windows 版放在独立的 `ducp-windows/` Rust 工程中。Swift/macOS 工程保持独立；两边共享功能规格和测试案例，不通过 FFI 强行共享 UI 或平台实现。

```text
ducp-windows/
├── Cargo.toml
├── src/
│   ├── main.rs
│   ├── core/
│   │   ├── settings.rs
│   │   ├── clipboard_history.rs
│   │   ├── shortcut.rs
│   │   ├── gesture_classifier.rs
│   │   └── key_content_extractor.rs
│   ├── platform/
│   │   ├── win32_window.rs
│   │   ├── input_hooks.rs
│   │   ├── clipboard_listener.rs
│   │   ├── keyboard_poster.rs
│   │   ├── explorer_folder.rs
│   │   ├── terminal_launcher.rs
│   │   └── security.rs
│   └── app/
│       ├── tray_icon.rs
│       ├── popup_window.rs
│       ├── history_window.rs
│       └── settings_window.rs
└── tests/
    ├── core_tests.rs
    └── platform_fakes.rs
```

第一版平台依赖以 Rust 标准库和 Microsoft 官方 `windows` crate 为主。`windows` crate 用于 Win32、User32、Shell、COM、Clipboard、Security、Uiautomation 相关 API；业务层不暴露 Win32 句柄和消息类型。

## 5. 核心与平台边界

### 5.1 Core

Core 只处理可确定测试的业务规则：

- `Settings`：读取/写入设置，默认值与 1...100 数量限制。
- `ClipboardHistoryStore`：基线、去重、裁剪、关闭清空和复制动作。
- `Shortcut`：物理键码、稳定 modifier bits、归一化和匹配。
- `GestureClassifier`：下一次双击、Shift 双击、确认粘贴状态。
- `KeyContentExtractor`：关键内容和完整选区策略。

Core 通过 trait 接收剪贴板、计时器、输入发送和状态查询，不直接调用 `windows` crate。

### 5.2 Win32 消息窗口

应用创建一个隐藏消息窗口作为 Win32 事件汇聚点，负责：

- `WM_CLIPBOARDUPDATE`。
- 托盘图标回调消息。
- 菜单窗口创建、关闭和焦点变化。
- 定时器和后台工作线程的结果投递。

窗口过程只把消息转换为内部事件并投递到应用状态机，不在回调里运行耗时 COM 或剪贴板逻辑。

### 5.3 全局输入与键盘发送

启用 ducp 后安装 `SetWindowsHookExW(WH_MOUSE_LL)` 低级鼠标钩子；禁用、退出、安全桌面或会话不安全时立即卸载。钩子只负责拖选结束和双击判断，不能阻塞消息循环。

复制和粘贴使用 `SendInput` 发送 `Ctrl+C` / `Ctrl+V`，并写入 ducp 自有的 injected-event 标记，避免自己的事件再次触发业务。发送前后重新检查权限、会话和目标窗口状态。

目标窗口运行在更高完整性级别时，Windows 可能阻止 `SendInput`。此时返回不可用错误，原鼠标/键盘事件继续传递，不请求管理员权限。

### 5.4 剪贴板监听

隐藏消息窗口调用 `AddClipboardFormatListener`，收到 `WM_CLIPBOARDUPDATE` 后读取 `CF_UNICODETEXT`。更新流程先读取当前序号和文本，再经过 Core 的非空、纯文本和去重规则。

历史服务启用时先用 `GetClipboardSequenceNumber` 建立基线，再注册监听；启用前发生的变化不会追加入历史。停止时注销监听并清空内存数组。任何写入失败都不改变历史顺序，不重写其他格式的剪贴板。

### 5.5 Explorer 文件夹读取

Explorer 适配器先确认 `GetForegroundWindow` 属于 `CabinetWClass` 或 `ExploreWClass`。之后通过 Shell COM 的 `IShellWindows` 枚举 Explorer 窗口，按窗口句柄匹配并读取 `IWebBrowserApp.LocationURL`，将 `file:` URL 解码为本地路径。

路径必须存在、是目录且当前进程可读取。读取失败分类为 `notExplorer`、`noWindow`、`notDirectory` 或 `unavailable`，不返回旧缓存路径。

### 5.6 终端和路径适配器

Terminal 启动器先用 `SearchPathW` 查找 `wt.exe`，使用安全构造的参数打开指定目录；找不到时使用 PowerShell 可执行文件并把目录作为工作目录传给 `ShellExecuteExW`，不拼接未经转义的 shell 命令。

路径写入使用 `OpenClipboard`、`EmptyClipboard` 和 `SetClipboardData(CF_UNICODETEXT)` 的独立适配器。业务层只接收 `write_path(path)` 成功或失败结果。

## 6. 状态、持久化与安全

- 设置文件：`%APPDATA%\\ducp\\settings.json`，使用临时文件写入后原子替换；文件损坏时回退安全默认值。
- 设置文件只保存开关、数量、粘贴模式、文本策略和快捷键，不保存剪贴板文本。
- 剪贴板历史只存在进程内存；关闭开关、退出和重启立即清空。
- 运行在锁屏、登录界面或安全桌面时停止监听并放行输入。
- UI Automation 明确识别为密码控件时不执行复制/粘贴；识别失败时不伪造“安全”状态，并依靠全局安全桌面、会话和完整性检查 fail-closed。
- 应用不请求管理员权限，不修改 UAC 策略，不注入其他进程。
- 不写入持久日志、遥测或诊断文件；错误只通过内存中的错误枚举传给 UI，不包含剪贴板文本、窗口输入内容或敏感路径。

## 7. 错误处理

所有平台适配器返回可测试的错误枚举，UI 显示中文短提示：

- Explorer 不是前台或没有可读窗口：`请先在 Explorer 中打开文件夹`。
- 自动化/COM/路径解析失败：`暂时无法读取当前文件夹`。
- Windows Terminal 不可用且 PowerShell 启动失败：`无法打开终端`。
- 剪贴板占用或写入失败：`无法写入剪贴板`。
- 目标窗口权限更高或安全桌面：`当前窗口不允许 ducp 操作`。

错误不会停止整个托盘程序；只有输入钩子或消息窗口无法创建时，才将 ducp 置为停用并提示重新启动。

## 8. 测试与验收

### 8.1 自动化测试

- Core：默认设置、JSON 损坏回退、数量边界、历史基线、空值/非文本过滤、重复移动、关闭清空、快捷键精确匹配和录入取消。
- 输入：拖选结束、双击/Shift 双击分类、注入事件标记、停止卸载钩子。
- 剪贴板：`WM_CLIPBOARDUPDATE` 转换、纯文本读取、写入失败和格式保留。
- Explorer：前台判断、窗口句柄匹配、URL 解码、目录验证和错误分类。
- Terminal：Windows Terminal 路径、PowerShell 回退、包含空格和特殊字符的目录参数。
- UI：按钮禁用状态、历史点击复制并关闭、菜单关闭移除快捷键处理器。

### 8.2 Windows 真机验收

在 Windows 10 22H2 和 Windows 11 x64 分别验证：

1. 普通文本选区复制和双击粘贴。
2. `Shift` 双击、立即粘贴、确认粘贴和完整选区策略。
3. Explorer 当前目录打开 Windows Terminal 或 PowerShell。
4. 复制普通 Windows 路径。
5. `Alt+V` 和自定义快捷键只在 ducp 托盘窗口打开时生效。
6. 剪贴板历史顺序、去重、数量裁剪、点击复制和关闭清空。
7. 图片、文件、附件和空选择不进入历史。
8. 锁屏、安全桌面和高权限目标窗口 fail-closed。

## 9. 构建与分发

构建命令：

```powershell
cargo test
cargo build --release
Get-FileHash .\\target\\release\\ducp.exe -Algorithm SHA256
```

发布目录只包含 `ducp.exe` 和 SHA-256 校验值。便携程序首次运行时创建 `%APPDATA%\\ducp` 设置目录，不创建服务、不写注册表、不要求安装步骤。公开分发时建议使用 Authenticode 代码签名；未签名版本可能触发 SmartScreen 提示，但不影响功能。

## 10. 实现顺序

1. 创建 Rust 工程和 Core 纯逻辑，先完成单元测试。
2. 实现 Win32 消息窗口、剪贴板监听和 `SendInput` 适配器。
3. 实现低级鼠标钩子和现有复制/双击状态机。
4. 实现 Explorer COM、Windows Terminal/PowerShell 和路径复制。
5. 实现托盘窗口、历史面板和菜单内快捷键录入。
6. 完成 Windows 10/11 真机验收、Release 构建和便携包校验。

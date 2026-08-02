# ducp Finder 操作与内存剪贴板历史设计

日期：2026-08-02

状态：已通过交互设计确认，待用户审阅

## 1. 背景

ducp 当前是一个 macOS 菜单栏复制工具，负责拖选复制、双击粘贴和可选的关键内容提取。用户希望在同一个菜单栏入口中增加两类工具：

1. 读取最前面的 Finder 窗口目录，在该目录打开系统 Terminal。
2. 复制当前 Finder 窗口目录的普通 POSIX 路径。
3. 提供可选的运行期文本剪贴板历史，通过 `Option+V` 在已打开的 ducp 菜单中查看。

## 2. 目标

- 用户打开 Finder 文件夹后，点击菜单栏 ducp 即可执行两个 Finder 操作。
- 当前最前面的应用不是 Finder 或 Finder 没有窗口时，两个 Finder 操作不可用并给出提示。
- 剪贴板历史默认关闭；用户主动开启后，记录 ducp 运行期间所有应用产生的文本剪贴板变化。
- 历史只保存在内存中，退出 ducp 或关闭开关后清空，不写磁盘。
- 历史默认保留 20 条，可配置为 1 到 100 条。
- 历史按最新到最旧显示，重复文本去重并移动到最上方；点击记录立即复制并关闭历史面板。
- `Option+V` 只在 ducp 菜单窗口打开期间生效，不拦截其他应用的正常输入，并提供鼠标点击入口。
- 新模块与现有全局复制、粘贴和安全边界保持隔离。

## 3. 非目标

- 不增加 Finder 右键菜单、Finder Sync 扩展或 Quick Action。
- 不记录图片、文件、附件或其他非文本剪贴板载荷。
- 不把剪贴板历史跨进程、跨用户或跨重启保存。
- 不实现 iTerm2、第三方终端或系统默认终端选择。
- 不做全局 `Option+V` 监听，不覆盖其他应用的特殊字符输入。
- 不增加 AI、网络、遥测或云同步。

## 4. 已确认的用户交互

### 4.1 Finder 操作

用户先在 Finder 中打开目标文件夹，再打开菜单栏 ducp。

菜单中新增两个操作：

- `在此处打开终端`：使用 macOS 自带 Terminal，在当前 Finder 窗口目录打开终端会话。
- `复制当前文件夹路径`：把目录的普通 POSIX 路径（例如 `/Users/mk/Documents/项目`）写入系统剪贴板。

目录来源固定为最前面的 Finder 窗口正在显示的目录，不读取 Finder 中选中的文件或文件夹。菜单打开时刷新可用状态；若当前前台不是 Finder、Finder 没有窗口、窗口目标不是目录或读取失败，两个按钮禁用，并显示“请先打开 Finder 文件夹”或更具体的失败原因。

### 4.2 剪贴板历史

菜单中新增 `剪贴板历史` 入口，并提供 `Option+V` 键盘快捷键。快捷键只注册到 ducp 的菜单栏窗口，菜单没有打开时不处理该组合键。

历史面板按时间倒序展示文本记录。点击一条记录后立即写回系统剪贴板并关闭面板，不需要额外的确认按钮。

设置中新增：

- `记录剪贴板历史`：默认关闭。开启后才启动监控。
- `历史数量`：默认 20，允许设置 1 到 100。

开关和数量设置保存到现有设置存储中；具体文本历史不保存。关闭开关时立即停止监控并清空内存历史。重新打开或重启程序时从空历史开始，不把开启前已有的系统剪贴板内容追加入历史。

## 5. 架构

### 5.1 FinderFolderService

新增 Finder 文件夹服务，负责 Finder 上下文和两个动作，不放入 `DucpCoordinator`。

建议接口边界：

```swift
protocol FinderFolderProviding {
    func currentFolderURL() -> URL?
}

protocol TerminalOpening {
    func openTerminal(at folderURL: URL) throws
}

protocol PathClipboardWriting {
    func writePath(_ folderURL: URL) throws
}
```

生产实现使用 `NSAppleScript` 查询 Finder 的最前面窗口目标，并将 alias 转换为 POSIX 路径。Terminal 使用 `NSWorkspace` 启动系统 Terminal 并传入目录 URL；路径写入使用 `NSPasteboard.general` 的字符串表示。

自动化调用失败时返回可分类错误，不吞掉失败。测试使用注入的脚本执行器、工作区打开器和剪贴板写入器，避免测试控制真实 Finder、Terminal 或系统剪贴板。

### 5.2 ClipboardHistoryStore

新增主线程隔离的 `ObservableObject`，负责内存历史、去重、上限和 UI 状态；系统剪贴板轮询与历史整理通过独立的小协议注入。

建议职责：

- `start()`：以当前 `NSPasteboard.changeCount` 建立基线，启动定时检查；不立即记录基线之前的内容。
- `stop()`：取消定时器、清空历史和临时状态。
- `refresh()`：检测 change count 变化，只读取 `NSPasteboard.general.string(forType: .string)`。
- `copy(item:)`：将历史文本写回系统剪贴板，并通知菜单关闭历史面板。
- `setLimit(_:)`：将值限制在 1 到 100，并从最旧记录开始裁剪。

macOS 没有可依赖的通用剪贴板变化通知，因此生产实现使用约 250 ms 的主 RunLoop 定时检查 `changeCount`。只要文本变化，且内容非空，就加入历史；图片、文件、附件、未知 UTI 或空字符串忽略。相同文本再次出现时删除旧位置并插入顶部。该服务不读取或写入磁盘，不输出文本日志。

历史条目只需保存文本和内存中的插入顺序，不保存来源应用或其他额外元数据；UI 按插入顺序倒序显示记录文本。

### 5.3 应用装配

`AppDelegate` 创建 Finder 服务和剪贴板历史服务，并注入 `MenuBarContentView`。`DucpCoordinator`、`SelectionCopyController` 和 `PasteController` 不直接依赖新服务，现有复制/粘贴动作边界保持不变。

菜单视图在显示时刷新 Finder 可用状态；历史开关变化时调用 `ClipboardHistoryStore.start()` 或 `stop()`。`Option+V` 通过 SwiftUI 的本地 `keyboardShortcut` 绑定到打开历史面板的动作，鼠标点击入口执行相同动作。

## 6. 权限与安全

- Finder AppleScript 需要 macOS 自动化权限。`Ducp-Info.plist` 增加 `NSAppleEventsUsageDescription`，说明 ducp 只读取最前面 Finder 窗口的当前目录。
- 用户拒绝自动化权限时，Finder 按钮保持不可用，并提示到“系统设置 > 隐私与安全性 > 自动化”允许 ducp 控制 Finder。
- Finder 自动化失败不会停止现有辅助功能、输入监控或复制粘贴监听。
- 剪贴板历史默认关闭；关闭后不再读取系统剪贴板并清空内存内容。
- 剪贴板历史只记录文本，不重写非文本载荷，不写入用户目录，不上传网络。
- 现有安全输入、安全文本框、登录窗口和锁屏 fail-closed 行为不变。
- `Option+V` 不安装新的全局事件 Tap，不影响其他应用的输入。

## 7. 测试与验收

### 7.1 自动化测试

- Finder 服务：前台 Finder 有窗口时返回正确目录；非 Finder、无窗口、非目录目标、脚本错误和权限错误均返回不可用错误。
- Terminal 与路径写入：将正确目录传给打开器，将正确 POSIX 路径传给剪贴板写入器。
- 剪贴板历史：默认关闭、开启后从基线之后开始记录、只收文本、忽略空值和非文本、重复值移到顶部、按上限裁剪、关闭时清空、点击历史记录写回文本。
- 设置：历史开关和 1 到 100 的数量读写；非法数量归一化到边界。
- 现有 ducp 全量 XCTest 回归保持通过。

### 7.2 手工验收

- 在 Finder 普通文件夹打开菜单，分别验证打开 Terminal 和复制路径。
- 切换到其他应用或关闭 Finder 窗口，确认两个 Finder 按钮禁用并显示提示。
- 首次使用时验证自动化权限提示和拒绝后的提示路径。
- 打开历史开关，在 TextEdit、Safari 等应用复制文本，确认按时间倒序出现、重复值去重、数量限制生效。
- 按 `Option+V` 打开历史面板，点击记录后确认剪贴板更新且面板关闭。
- 复制图片、文件和附件，确认不会进入文本历史。
- 关闭开关、退出并重新启动 ducp，确认历史内容清空；设置开关和数量按预期保留。
- 在其他应用输入特殊字符时确认 `Option+V` 没有被 ducp 拦截。

## 8. 发布说明

新增 Finder 自动化用途说明和菜单栏功能后，DMG 用户首次使用可能会遇到额外的自动化权限提示。该权限与现有“辅助功能”和“输入监控”权限独立，DMG 不能自动授予，README 需要补充说明。

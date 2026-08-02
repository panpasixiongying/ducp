# ducp 用户教程

这份教程面向第一次使用 ducp 的用户。ducp 是菜单栏/托盘工具，不会在 Dock 或桌面上显示普通主窗口。

当前预构建：macOS 14+ Apple Silicon（arm64）和 Windows 10 22H2/11 x64。其他架构需要从源码构建。

## 1. 安装

### macOS

下载 `ducp-macos-arm64.dmg`，打开后将 `ducp.app` 拖到“应用程序”。启动后，菜单栏右侧会出现 ducp 图标。

在系统设置中打开：

1. “隐私与安全性 > 辅助功能 > ducp”。
2. “隐私与安全性 > 输入监控 > ducp”。
3. 需要 Finder 操作时，在“隐私与安全性 > 自动化”允许 ducp 控制 Finder。

如果开关打开后又关闭，优先确认权限授予对象是 `/Applications/ducp.app`，而不是 Terminal、Swift 可执行文件或旧版本副本。修改权限后完全退出并重新启动 ducp。

### Windows

解压 `ducp-windows-x64.zip`，直接运行 `ducp.exe`。它是便携程序，不创建安装目录、服务、开机启动项或注册表配置。设置保存在 `%APPDATA%\\ducp\\settings.json`。

## 2. 第一次复制和粘贴

1. 打开 TextEdit、浏览器或其他支持标准复制的应用。
2. 拖拽选中一段文字并松开鼠标。
3. 等待来源应用完成复制；ducp 会调用系统标准复制动作。
4. 打开目标应用，在“下一次双击”模式下双击一次即可请求粘贴。

第一次点击仍交给目标应用，第二次点击才由 ducp 作为粘贴触发。如果不希望依赖上一次复制，切换到“Shift + 双击”，然后按住 Shift 双击。

粘贴动作可以选“立即粘贴”或“确认后粘贴”。确认模式下，先检查鼠标旁的确认控件，再点击“粘贴”。

## 3. 选择复制内容

“关键内容”适合网页、配置、日志和代码片段。它只在纯文本上运行本地规则，可能识别：

- URL 和邮箱
- `key=value` 或类似键值行
- 电话号码
- fenced code block
- 列表和表格值

需要保留原始换行和全部选区时，选择“完整选区”。图片、文件、PDF、附件和未知剪贴板格式不会被改写。

## 4. Finder/Explorer 操作

先把目标文件夹显示在最前面：

- macOS 用 Finder 打开文件夹。
- Windows 用 Explorer 打开文件夹。

再打开 ducp 菜单：

- “在终端打开”会在该目录打开 Terminal、Windows Terminal 或 PowerShell。
- “复制文件夹路径”只复制当前窗口目录，不复制选中文件的路径。

如果按钮不可用，说明当前最前方不是 Finder/Explorer、没有打开窗口，或路径暂时不可读取。ducp 不使用上一次缓存路径替代当前状态。

## 5. 剪贴板历史

在菜单中打开剪贴板历史开关后，ducp 从当前剪贴板序号开始记录非空纯文本。历史默认保留 20 条，可调整为 1-100 条。

默认快捷键：

- macOS：`Option+V`
- Windows：`Alt+V`

快捷键仅在 ducp 菜单窗口打开且处于活动状态时生效。菜单关闭时，`Option+V`/`Alt+V` 完全交给当前应用，不会改变正常打字。点击历史行会立即复制并关闭面板。

历史不进入设置文件；关闭历史、退出或重启后清空。图片、文件、附件、空值不会进入历史。

## 6. 自定义快捷键

打开菜单中的“录入快捷键”，按下希望使用的组合键。组合必须包含至少一个修饰键；`Esc` 取消录入；不带修饰键的按键不会保存。

## 7. 常见问题

### 开关无法保持打开

macOS：检查 Accessibility、Input Monitoring 和必要的 Automation 权限是否授予当前 `/Applications/ducp.app`。安全输入或锁屏状态也会让功能保持停用。

Windows：如果目标窗口以更高完整性运行、处于安全桌面或是密码控件，ducp 会拒绝模拟键盘事件。请在普通窗口中测试，不要用管理员身份强行运行 ducp。

### 选中文字但没有复制

确认来源应用支持标准 `Cmd+C`/`Ctrl+C`，没有处于密码框或安全输入状态，并等待选区完成后再观察剪贴板。ducp 不读取或修改不可识别的非文本载荷。

### 双击没有粘贴

确认 ducp 已启用、复制成功且仍在 60 秒窗口内；或者改用 Shift 双击。目标应用需要支持标准 `Cmd+V`/`Ctrl+V`。

### Windows SmartScreen 提示

公开构建没有 Authenticode 签名。确认下载地址和 SHA-256 后再决定是否运行；程序不需要管理员权限。

## 8. 数据边界

ducp 不联网、不使用 AI、不记录日志、不发送遥测。剪贴板历史只在内存中存在。macOS 隐私权限由系统控制，Windows 安全边界由系统控制；程序不会绕过这些限制。

源代码使用 [PolyForm Noncommercial 1.0.0](../LICENSES/POLYFORM-NONCOMMERCIAL-1.0.0.txt)，禁止商业使用；文档使用 [CC BY-NC 4.0](../LICENSES/CC-BY-NC-4.0.txt)。作者：`panpasixiongying`，项目地址：[GitHub](https://github.com/panpasixiongying/ducp)。

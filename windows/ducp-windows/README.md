# ducp Windows 版

这是 ducp 的 Windows 10 22H2 / Windows 11 x64 原生客户端，使用 Rust、Microsoft `windows` crate 和 Win32 托盘窗口。

## 构建

在 Windows x64 的 Rust stable 环境运行仓库根目录脚本：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\build-windows.ps1
```

脚本会执行 `cargo fmt -- --check`、`cargo test --all-targets` 和 `cargo build --release`，然后输出：

```text
dist\ducp.exe
dist\ducp.exe.sha256
```

也可以直接在本目录运行 `cargo test --all-targets` 或 `cargo build --release`。二进制名称固定为 `ducp.exe`。

## 便携运行

复制 `dist\ducp.exe` 到目标电脑后直接运行即可，不需要安装器、管理员权限、服务或注册表自启动。设置文件位于 `%APPDATA%\ducp\settings.json`。剪贴板历史默认关闭，只记录内存中的非空 Unicode 纯文本，退出或重启后清空，不会写入设置文件。

托盘菜单提供启用开关、双击粘贴模式、立即/确认粘贴、关键内容/全部选区、Explorer 当前目录操作、历史面板和快捷键录入。Windows Terminal 存在时在当前 Explorer 目录打开 `wt.exe`，否则回退到 PowerShell；路径复制使用普通 Windows 路径。

默认 `Alt+V` 只在 ducp 菜单窗口活动期间生效。自定义快捷键同样只在该窗口活动期间匹配，不使用 `RegisterHotKey`，不会改变其他应用中的正常打字。

程序不会记录剪贴板文本、文件路径、日志、遥测或网络数据。安全桌面、锁屏、非活动会话、密码控件和高完整性目标会阻止复制/粘贴并放行原始输入。

## 发布注意

未签名的公开分发版本可能触发 Windows SmartScreen。使用 Authenticode 签名可以降低提示，但不会改变程序的便携行为，也不会替用户授予管理员权限。

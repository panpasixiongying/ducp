# ducp GitHub 发布与跨平台构建设计

日期：2026-08-02

状态：已确认发布目标，待实施计划执行

## 1. 目标

将 ducp 整理为可公开分发的 GitHub 仓库，并建立可重复的 GitHub Actions 发布流程：

- macOS 构建 Apple Silicon（arm64）`.dmg`。
- Windows 构建 Windows 10/11 x64（`x86_64-pc-windows-msvc`）单文件 `.exe`。
- 其他 CPU 架构不上传预构建文件，在文档中提供本地构建说明。
- 每次推送和 Pull Request 都能验证构建；推送 `v*` 标签时自动创建 GitHub Release。
- 公开提供个人与非商业使用，但明确禁止商业使用。

## 2. 仓库与许可证

仓库默认命名为 `ducp`。如果 GitHub 上该名称已被占用，创建流程使用 `ducp-copy-tool` 作为后备名称。仓库为公开仓库，默认分支为 `main`。

许可证使用 PolyForm Noncommercial 1.0.0。它适合软件项目，允许个人和非商业组织使用、修改和再分发，禁止商业用途。README 和 LICENSE 中都要用中文和英文明确说明限制；不得把 CC BY-NC 当作软件许可证使用。

## 3. 提交内容边界

### 3.1 保留

- Swift/macOS 源码、资源和 XCTest。
- `windows/ducp-windows` Rust/Win32 源码、Cargo 清单、锁文件和测试。
- 可复现的 `scripts/` 构建与测试脚本。
- `.github/workflows/` 工作流。
- 根 README、双语用户教程、设计理念、架构/安全说明和发布说明。
- `Package.swift`、`Resources/`、`.gitignore` 和许可证文件。

### 3.2 排除

- `.build/`、Rust `target/`、`dist/` 和其他编译缓存。
- `.worktrees/`、`.superpowers/` 和内部代理过程报告。
- `.DS_Store`、本机 `.app`、`.dmg`、`.zip`、`.exe` 以及上传临时文件。
- 签名证书、Apple notarization profile、GitHub token 和任何本机设置。

## 4. GitHub Actions

工作流文件为 `.github/workflows/build.yml`，使用官方/广泛维护的 Actions，并固定主要 action 到明确的主版本。

### 4.1 触发条件

- `push` 到 `main`。
- 所有 `pull_request`。
- `workflow_dispatch` 手动触发。
- 推送符合 `v*` 的标签时，在构建完成后创建 Release。

### 4.2 macOS job

- runner：`macos-14`。
- 执行 Swift 测试和 release 构建。
- 运行仓库已有的 `scripts/build-macos-dmg.sh`。
- 产物：`ducp-macos-arm64.dmg`。
- 未配置签名/公证 secrets 时仍生成未签名 DMG，并在 README 中说明 Gatekeeper 和隐私权限要求。

### 4.3 Windows job

- runner：`windows-2022`。
- Rust stable target：`x86_64-pc-windows-msvc`。
- 执行 `cargo fmt -- --check`、`cargo test --all-targets`、`cargo clippy --all-targets --all-features -- -D warnings` 和 release 构建。
- 运行 PowerShell 发布脚本，复制单文件并生成 SHA-256。
- 产物：`ducp-windows-x64.zip`，包含 `ducp.exe` 与 `ducp.exe.sha256`。
- 不创建安装器、不写服务、不请求管理员权限。

### 4.4 Release

标签构建完成后，将 DMG 和 Windows zip 附加到同名 GitHub Release。Release 文案必须注明构建架构、未签名状态和非商业许可证限制。工作流只使用 `GITHUB_TOKEN`，不把 token 写入仓库文件。

## 5. 公开文档

- `README.md`：双语入口、功能摘要、下载入口、平台支持矩阵、许可证警告。
- `README.zh-CN.md`：完整中文说明。
- `README.en.md`：完整英文说明。
- `docs/USER_GUIDE.zh-CN.md` / `docs/USER_GUIDE.en.md`：安装、权限、选区复制、双击粘贴、Finder/Explorer 操作、剪贴板历史、故障排查。
- `docs/DESIGN_PRINCIPLES.zh-CN.md` / `docs/DESIGN_PRINCIPLES.en.md`：产品定位、隐私边界、平台原生策略、失败关闭和非目标。
- `docs/BUILDING.md`：本地构建和其他架构构建说明。
- `docs/RELEASING.md`：标签发布、可选签名/公证 secrets、产物校验和许可证注意事项。

文档不得暗示程序会自动获得 macOS 隐私权限、绕过 Windows 安全边界或支持未验证的架构。

## 6. 验收标准

1. `git ls-files` 不包含构建缓存、临时文件、工作树、内部过程文档或本机产物。
2. GitHub Actions 在 PR 和 `main` 推送上成功运行 macOS 测试/DMG job 与 Windows x64 job。
3. 推送 `v*` 标签时产生 Release，附件名称和 SHA-256 文件正确。
4. README、教程、设计理念和发布说明中英文内容一致，下载架构和权限限制明确。
5. 许可证文本完整且禁止商业使用的范围没有被文档弱化或误述。
6. 本地 Swift 测试、Rust 测试/Clippy 和工作流 YAML 静态检查通过。
7. 无法在本机验证 Windows 真机行为时，发布说明明确记录该限制，而不是宣称已完成真机验收。


# Building ducp / 构建 ducp

## Supported hosted targets / CI 目标

GitHub Actions builds only these targets:

- macOS arm64: macOS 14 or newer, Apple Silicon, DMG
- Windows 10 22H2/11, x64 (`x86_64-pc-windows-msvc`), portable EXE ZIP

GitHub Actions 只构建以上两个目标。Intel Mac、Windows ARM 和 32 位 Windows 需要用户在对应开发环境中自行构建。

## macOS

Requirements: macOS 14+, a complete Xcode installation, Swift Package Manager, and the command-line tools.

```sh
swift test
swift build -c release
./scripts/test-macos-app-bundle.sh
./scripts/build-macos-app.sh
./scripts/build-macos-dmg.sh
open .build/release/ducp-0.1.0-macos-arm64.dmg
```

The app must be launched from the `.app` bundle so macOS privacy permissions attach to the distributed identity. The default local build is ad-hoc signed. For a Developer ID build, set `DUCP_SIGNING_IDENTITY`; for local notarization, also set `DUCP_NOTARY_PROFILE` and run with `DUCP_NOTARIZE=1`.

The DMG architecture is derived from the built binary. The hosted workflow sets `DUCP_DMG_PATH` to `dist/ducp-macos-arm64.dmg` and verifies the runner is arm64.

## Windows x64

Requirements: Windows 10/11 x64, Rust stable, Cargo, and PowerShell. The Microsoft Visual C++ build tools are supplied by the standard Rust MSVC toolchain.

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\build-windows.ps1
```

The script runs formatting, tests, and release compilation, then writes:

```text
dist\\ducp.exe
dist\\ducp.exe.sha256
```

The EXE is portable. It does not require administrator rights, an installer, a service, or a startup registry entry. The hosted workflow additionally runs Clippy and packages both files into `ducp-windows-x64.zip`.

## Other architectures / 其他架构

Other targets are intentionally not promised by the release workflow. To build one locally, install the matching Swift/Rust target, provide that platform's SDK and linker, and run the platform tests before distributing. Win32 behavior must be smoke-tested on the target Windows version; a successful cross-compilation on macOS is not a Windows runtime test.

Do not rename an arm64 DMG or x64 EXE and claim it supports another architecture.

## Security and signing / 安全与签名

Public CI artifacts are unsigned unless signing credentials are deliberately configured. Do not commit certificates, notarization profiles, Authenticode keys, or tokens. Keep such values in local keychains or GitHub encrypted secrets and ensure workflow logs never print them.

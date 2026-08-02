# Releasing ducp / 发布 ducp

## Before tagging / 打标签前

1. Confirm the supported targets remain macOS arm64 and Windows x64.
2. Run the local tests and public-tree validator.
3. Check that README, user guides, design principles, and license wording agree.
4. Inspect `git ls-files`; never include `.build`, `target`, `dist`, archives, executables, credentials, or internal process files.
5. Decide whether this build is unsigned. The default workflow is unsigned.

本项目使用 PolyForm Noncommercial 1.0.0 许可源代码，禁止商业使用；文档使用 CC BY-NC 4.0。发布说明必须保留这两个限制。

## Create a release / 创建 Release

Push a version tag from the cleaned `main` branch:

```sh
git checkout main
git pull --ff-only
git tag -a v0.1.0 -m "ducp 0.1.0"
git push origin v0.1.0
```

The tag triggers `.github/workflows/build.yml`. It runs:

- `macos-14`: Swift tests and `ducp-macos-arm64.dmg`
- `windows-2022`: Rust format/tests/Clippy and `ducp-windows-x64.zip`
- `ubuntu-latest`: attaches both artifacts to the GitHub Release

The Windows ZIP contains `ducp.exe` and `ducp.exe.sha256`. Verify hashes after downloading:

```powershell
Get-FileHash .\ducp.exe -Algorithm SHA256
Get-Content .\ducp.exe.sha256
```

## Signing / 签名

The public workflow does not require or store signing material. macOS local packaging supports `DUCP_SIGNING_IDENTITY`, `DUCP_HARDENED_RUNTIME`, `DUCP_NOTARY_PROFILE`, and `DUCP_NOTARIZE=1`; use a Developer ID certificate and an approved notary profile for public signed DMGs. Windows public builds may trigger SmartScreen until an Authenticode certificate is configured.

Signing keys, certificates, profiles, and tokens belong in keychains or encrypted CI secrets only. Never put them in Git, an artifact, a README, or a command line printed to logs.

## Release notes / 发布说明

Every release note must state:

- exact architecture and minimum OS
- whether files are signed/notarized
- required macOS privacy permissions
- portable Windows behavior and SmartScreen status
- PolyForm Noncommercial code license and CC BY-NC documentation license
- any manual Windows or target-version testing that was not performed

Do not claim support for an architecture or security property that only compiled successfully without target-machine testing.

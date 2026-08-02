#!/usr/bin/env bash
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
cd "$repo_root"

files=(
    README.md
    README.zh-CN.md
    README.en.md
    docs/USER_GUIDE.zh-CN.md
    docs/USER_GUIDE.en.md
    docs/DESIGN_PRINCIPLES.zh-CN.md
    docs/DESIGN_PRINCIPLES.en.md
    docs/BUILDING.md
    docs/RELEASING.md
)
for file in "${files[@]}"; do
    test -f "$file" || { printf 'missing documentation: %s\n' "$file" >&2; exit 1; }
done

for file in README.zh-CN.md README.en.md docs/USER_GUIDE.zh-CN.md docs/USER_GUIDE.en.md; do
    grep -Fq 'Windows 10' "$file"
    grep -Fq 'x64' "$file"
    grep -Fq 'PolyForm Noncommercial' "$file"
    grep -Fq 'CC BY-NC 4.0' "$file"
    grep -Fq 'panpasixiongying/ducp' "$file"
done

grep -Fq 'Option+V' docs/USER_GUIDE.zh-CN.md
grep -Fq 'Alt+V' docs/USER_GUIDE.zh-CN.md
grep -Fq 'Option+V' docs/USER_GUIDE.en.md
grep -Fq 'Alt+V' docs/USER_GUIDE.en.md
grep -Fq 'macOS arm64' docs/BUILDING.md
grep -Fq 'Windows x64' docs/BUILDING.md
grep -Fq 'v0.1.0' docs/RELEASING.md

printf '%s\n' 'bilingual documentation parity checks passed'

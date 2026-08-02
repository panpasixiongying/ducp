#!/usr/bin/env bash
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
cd "$repo_root"

failures=0
require_file() {
    if [[ ! -f "$1" ]]; then
        printf 'missing required file: %s\n' "$1" >&2
        failures=$((failures + 1))
    fi
}
require_text() {
    local pattern="$1"
    local file="$2"
    if ! grep -Eq "$pattern" "$file"; then
        printf 'missing required text in %s: %s\n' "$file" "$pattern" >&2
        failures=$((failures + 1))
    fi
}
require_fixed_text() {
    local text="$1"
    local file="$2"
    if ! grep -Fq -- "$text" "$file"; then
        printf 'missing required text in %s: %s\n' "$file" "$text" >&2
        failures=$((failures + 1))
    fi
}

require_file LICENSE
require_file LICENSES/POLYFORM-NONCOMMERCIAL-1.0.0.txt
require_file LICENSES/CC-BY-NC-4.0.txt
require_file .github/workflows/build.yml
require_text 'PolyForm Noncommercial License 1\.0\.0' LICENSES/POLYFORM-NONCOMMERCIAL-1.0.0.txt
require_text 'Attribution-NonCommercial 4\.0 International' LICENSES/CC-BY-NC-4.0.txt
require_text 'Commercial use is not permitted' LICENSE

if tracked_forbidden="$(git ls-files | grep -E '(^|/)(\.superpowers|docs/superpowers|\.build|target|dist)(/|$)|(^|/).*\.DS_Store$|(^|/).*(\.app|\.dmg|\.zip|\.exe)$' || true)"; then
    if [[ -n "$tracked_forbidden" ]]; then
        printf 'forbidden tracked paths:\n%s\n' "$tracked_forbidden" >&2
        failures=$((failures + 1))
    fi
fi

if [[ -f .github/workflows/build.yml ]]; then
    workflow=.github/workflows/build.yml
    for required in \
        'pull_request:' \
        'workflow_dispatch:' \
        'macos-14' \
        'windows-2022' \
        'x86_64-pc-windows-msvc' \
        'actions/upload-artifact@v4' \
        'actions/download-artifact@v4' \
        "startsWith(github.ref, 'refs/tags/v')"; do
        require_fixed_text "$required" "$workflow"
    done
fi

if (( failures > 0 )); then
    printf 'public tree validation failed with %d issue(s)\n' "$failures" >&2
    exit 1
fi

printf '%s\n' 'public tree, licenses, and workflow contract are valid'

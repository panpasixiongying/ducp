#!/usr/bin/env bash
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
app_bundle="$repo_root/.build/release/Ducp.app"
info_plist="$repo_root/Resources/Ducp-Info.plist"

test -f "$info_plist"
test -d "$app_bundle"
test -x "$app_bundle/Contents/MacOS/Ducp"
test -f "$app_bundle/Contents/Info.plist"

plutil -lint "$info_plist" >/dev/null
plutil -lint "$app_bundle/Contents/Info.plist" >/dev/null
test "$(plutil -extract CFBundleIdentifier raw "$app_bundle/Contents/Info.plist")" = "com.ducp.app"
test "$(plutil -extract CFBundleExecutable raw "$app_bundle/Contents/Info.plist")" = "Ducp"
test "$(plutil -extract LSUIElement raw "$app_bundle/Contents/Info.plist")" = "true"

# Finder automation: the manifest must declare NSAppleEventsUsageDescription so the
# Automation permission prompt explains what ducp does with Finder. The value must be
# non-empty and name Finder, both in the source manifest and in the built app manifest.
for plist in "$info_plist" "$app_bundle/Contents/Info.plist"; do
    usage_description="$(plutil -extract NSAppleEventsUsageDescription raw -o - "$plist")"
    test -n "$usage_description"
    [[ "$usage_description" == *Finder* ]]
done

echo "macOS app bundle manifest is valid: $app_bundle"

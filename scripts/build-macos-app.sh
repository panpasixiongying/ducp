#!/usr/bin/env bash
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
cd "$repo_root"

swift build -c release

release_binary="$repo_root/.build/release/Ducp"
app_bundle="$repo_root/.build/release/Ducp.app"

test -x "$release_binary"
rm -rf "$app_bundle"
mkdir -p "$app_bundle/Contents/MacOS"
cp "$release_binary" "$app_bundle/Contents/MacOS/Ducp"
cp "$repo_root/Resources/Ducp-Info.plist" "$app_bundle/Contents/Info.plist"

# Prefer the stable local identity when it exists so TCC permissions survive rebuilds.
# Fresh machines without that identity still get an ad-hoc bundle for local testing.
signing_identity="${DUCP_SIGNING_IDENTITY:--}"
auto_local_identity=0
if [[ "$signing_identity" == "-" ]] \
   && security find-identity -v -p codesigning 2>/dev/null | grep -Fq '"ducp Local Signing"'; then
    signing_identity="ducp Local Signing"
    auto_local_identity=1
fi
# Developer ID builds need a hardened runtime and a trusted timestamp for notarization.
# Keep local self-signed/ad-hoc builds lightweight so they work without a network.
hardened_runtime="${DUCP_HARDENED_RUNTIME:-}"
if [[ -z "$hardened_runtime" ]]; then
    case "$signing_identity" in
        -|"ducp Local Signing") hardened_runtime="0" ;;
        *) hardened_runtime="1" ;;
    esac
fi

codesign_args=(--force --deep --sign "$signing_identity")
if [[ "$hardened_runtime" == "1" ]]; then
    codesign_args+=(--options runtime --timestamp)
fi
if ! codesign "${codesign_args[@]}" "$app_bundle"; then
    if [[ "$auto_local_identity" != "1" ]]; then
        exit 1
    fi

    printf '%s\n' 'automatic local signing is unavailable; falling back to ad-hoc signing' >&2
    signing_identity="-"
    hardened_runtime="0"
    codesign \
        --force \
        --deep \
        --sign "$signing_identity" \
        --requirements '=designated => identifier "com.ducp.app"' \
        "$app_bundle"
fi
echo "signed with: $signing_identity"
echo "hardened runtime: $hardened_runtime"

echo "$app_bundle"

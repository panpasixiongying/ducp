#!/usr/bin/env bash
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
cd "$repo_root"

if [[ "${DUCP_NOTARIZE:-0}" == "1" ]]; then
    case "${DUCP_SIGNING_IDENTITY:-}" in
        ""|-)
            printf '%s\n' 'DUCP_NOTARIZE=1 requires DUCP_SIGNING_IDENTITY to name a Developer ID certificate.' >&2
            exit 2
            ;;
        "ducp Local Signing")
            printf '%s\n' 'ducp Local Signing cannot be notarized; use a Developer ID Application certificate.' >&2
            exit 2
            ;;
    esac
    export DUCP_HARDENED_RUNTIME=1
fi

"$repo_root/scripts/build-macos-app.sh" >/dev/null

app_bundle="$repo_root/.build/release/Ducp.app"
info_plist="$app_bundle/Contents/Info.plist"
test -d "$app_bundle"
test -f "$info_plist"

version="$(plutil -extract CFBundleShortVersionString raw -o - "$info_plist")"
binary="$app_bundle/Contents/MacOS/Ducp"
binary_arches="$(lipo -archs "$binary")"
if [[ "$binary_arches" == *arm64* && "$binary_arches" == *x86_64* ]]; then
    architecture_label="universal"
else
    architecture_label="${binary_arches// /-}"
fi

default_output="$repo_root/.build/release/ducp-${version}-macos-${architecture_label}.dmg"
dmg_output="${DUCP_DMG_PATH:-$default_output}"
mkdir -p "$(dirname "$dmg_output")"

staging_parent="$(mktemp -d "${TMPDIR:-/tmp}/ducp-dmg.XXXXXX")"
staging_dir="$staging_parent/ducp"
cleanup() {
    rm -rf "$staging_parent"
}
trap cleanup EXIT

mkdir -p "$staging_dir"
ditto "$app_bundle" "$staging_dir/ducp.app"
ln -s /Applications "$staging_dir/Applications"

rm -f "$dmg_output"
hdiutil create \
    -volname "ducp $version" \
    -srcfolder "$staging_dir" \
    -ov \
    -format UDZO \
    "$dmg_output" >/dev/null

codesign --verify --deep --strict "$app_bundle"
hdiutil verify "$dmg_output" >/dev/null
hdiutil imageinfo "$dmg_output" | grep -Fq 'Format: UDZO'

if [[ "${DUCP_NOTARIZE:-0}" == "1" ]]; then
    : "${DUCP_NOTARY_PROFILE:?DUCP_NOTARY_PROFILE must name an xcrun notarytool keychain profile}"
    xcrun notarytool submit "$dmg_output" \
        --keychain-profile "$DUCP_NOTARY_PROFILE" \
        --wait
    xcrun stapler staple "$dmg_output"
    xcrun stapler validate "$dmg_output"
fi

echo "DMG: $dmg_output"
echo "architecture: $binary_arches"
if [[ "${DUCP_NOTARIZE:-0}" == "1" ]]; then
    echo "notarization: stapled"
else
    echo "notarization: not requested"
fi

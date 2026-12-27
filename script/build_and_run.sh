#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
mode="${1:-run}"
case "$mode" in
    --build-only) ;;
    run|--logs|--verify|--debug) pkill -x Lunely >/dev/null 2>&1 || true ;;
    *) echo "Usage: $0 [--build-only|--logs|--verify|--debug]" >&2; exit 2 ;;
esac

swift build -c release --product Lunely
bin="$(swift build -c release --show-bin-path)"
swift script/icon.swift
iconutil -c icns .build/Lunely.iconset -o .build/Lunely.icns

# Sign in a temporary directory so cloud-backed projects can't inject Finder
# metadata into the bundle before codesign verifies its resources.
stage="$(mktemp -d)"
trap 'rm -rf "$stage"' EXIT
app="$stage/Lunely.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" dist
cp -X "$bin/Lunely" "$app/Contents/MacOS/Lunely"
# SwiftPM's release debug map includes absolute paths to local object files.
# Keep the original executable intact for LLDB and strip only the app copy.
if [[ "$mode" != "--debug" ]]; then
    xcrun strip -S "$app/Contents/MacOS/Lunely"
    if LC_ALL=C grep -aFq '/Users/' "$app/Contents/MacOS/Lunely"; then
        echo "Local home directory paths remain in the release executable" >&2
        exit 1
    fi
fi
cp -X Resources/Info.plist "$app/Contents/"
cp -X .build/Lunely.icns "$app/Contents/Resources/"
codesign --force --sign - --options runtime --entitlements Resources/Lunely.entitlements "$app"
codesign --verify --strict --verbose "$app"
ditto --norsrc "$app" dist/Lunely.app
codesign --verify --verbose dist/Lunely.app
./script/verify_version.sh
case "$mode" in
    --build-only) echo "Built dist/Lunely.app"; exit 0 ;;
    --debug) exec lldb -- dist/Lunely.app/Contents/MacOS/Lunely ;;
esac
/usr/bin/open -n dist/Lunely.app
case "$mode" in
    --logs) /usr/bin/log stream --level info --predicate 'process == "Lunely"' ;;
    --verify) sleep 2; pgrep -x Lunely >/dev/null ;;
esac

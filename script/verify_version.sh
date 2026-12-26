#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."

source_plist=Resources/Info.plist
bundle_plist=dist/Lunely.app/Contents/Info.plist
read_field() { plutil -extract "$2" raw -o - "$1"; }

version="$(read_field "$source_plist" CFBundleShortVersionString)"
build="$(read_field "$source_plist" CFBundleVersion)"
if [[ ! "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ || ! "$build" =~ ^[1-9][0-9]*$ ]]; then
    echo "Expected a three-part version and a positive integer build in $source_plist" >&2
    exit 1
fi
for field in CFBundleShortVersionString CFBundleVersion; do
    actual="$(read_field "$bundle_plist" "$field")"
    expected="$(read_field "$source_plist" "$field")"
    if [[ "$actual" != "$expected" ]]; then
        echo "Bundle $field is $actual, expected $expected" >&2
        exit 1
    fi
done
if [[ $# -gt 0 && "$1" != "v$version" ]]; then
    echo "Tag $1 does not match bundle version v$version" >&2
    exit 1
fi
echo "Verified Lunely $version (build $build)"

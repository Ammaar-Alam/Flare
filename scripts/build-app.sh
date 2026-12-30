#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
configuration="${1:-release}"
if [[ "$configuration" != "release" && "$configuration" != "debug" ]]; then
    echo "Usage: scripts/build-app.sh [release|debug]" >&2
    exit 2
fi
swift build -c "$configuration"
binary_directory="$(swift build -c "$configuration" --show-bin-path)"
bundle="$PWD/build/Flare.app"
rm -rf "$bundle"
mkdir -p "$bundle/Contents/MacOS" "$bundle/Contents/Resources"
install -S -m 755 "$binary_directory/Flare" "$bundle/Contents/MacOS/Flare"
install -S -m 644 Resources/Info.plist "$bundle/Contents/Info.plist"
install -S -m 644 LICENSE "$bundle/Contents/Resources/LICENSE.txt"
swift scripts/make-icon.swift assets/flare-icon.svg "$PWD/build/AppIcon.iconset"
iconutil -c icns build/AppIcon.iconset -o "$bundle/Contents/Resources/AppIcon.icns"
identity="${FLARE_SIGNING_IDENTITY:--}"
# hardened runtime and a timestamp are required for notarization
flags=(--force --sign "$identity")
[[ "$identity" != "-" ]] && flags+=(--options runtime --timestamp)
codesign "${flags[@]}" "$bundle"
codesign --verify --strict "$bundle"
echo "$bundle"

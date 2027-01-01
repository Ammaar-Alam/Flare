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
mkdir -p "$bundle/Contents/MacOS" "$bundle/Contents/Resources" "$bundle/Contents/Frameworks"
install -S -m 755 "$binary_directory/Flare" "$bundle/Contents/MacOS/Flare"
ditto "$binary_directory/Sparkle.framework" "$bundle/Contents/Frameworks/Sparkle.framework"
install -S -m 644 Resources/Info.plist "$bundle/Contents/Info.plist"
install -S -m 644 Resources/catalog-*.tsv "$bundle/Contents/Resources/"
install -S -m 644 LICENSE "$bundle/Contents/Resources/LICENSE.txt"
cat Resources/ThirdPartyLicenses.txt .build/checkouts/Sparkle/LICENSE > "$bundle/Contents/Resources/ThirdPartyLicenses.txt"
# the icon is an Icon Composer document, edit it with the app that ships in Xcode
xcrun actool Resources/AppIcon.icon --compile "$bundle/Contents/Resources" --app-icon AppIcon --platform macosx --minimum-deployment-target 26.0 --output-partial-info-plist build/icon.plist > /dev/null
identity="${FLARE_SIGNING_IDENTITY:--}"
# hardened runtime and a timestamp are required for notarization
flags=(--force --sign "$identity")
[[ "$identity" != "-" ]] && flags+=(--options runtime --timestamp)
# Sparkle's helpers are signed inside out before the framework and the app
sparkle="$bundle/Contents/Frameworks/Sparkle.framework/Versions/B"
codesign "${flags[@]}" "$sparkle/XPCServices/Installer.xpc"
codesign "${flags[@]}" --preserve-metadata=entitlements "$sparkle/XPCServices/Downloader.xpc"
codesign "${flags[@]}" "$sparkle/Autoupdate"
codesign "${flags[@]}" "$sparkle/Updater.app"
codesign "${flags[@]}" "$bundle/Contents/Frameworks/Sparkle.framework"
codesign "${flags[@]}" "$bundle"
codesign --verify --strict "$bundle"
echo "$bundle"

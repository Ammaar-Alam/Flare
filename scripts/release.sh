#!/bin/bash
# builds, signs, notarizes and staples build/Flare-<version>.dmg
set -euo pipefail
cd "$(dirname "$0")/.."
identity="${FLARE_SIGNING_IDENTITY:-$(security find-identity -v -p codesigning | awk -F'"' '/Developer ID Application/ { print $2; exit }')}"
profile="${FLARE_NOTARY_PROFILE:-flare-notary}"
if [[ -z "$identity" ]]; then
    echo "No Developer ID Application certificate found. Set FLARE_SIGNING_IDENTITY." >&2
    exit 1
fi
version="$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" Resources/Info.plist)"
FLARE_SIGNING_IDENTITY="$identity" scripts/build-app.sh release
# the update feed offers releases to Apple silicon only
lipo build/Flare.app/Contents/MacOS/Flare -verify_arch arm64
# installed copies refuse an update signed with another key
if [[ "$(.build/artifacts/sparkle/Sparkle/bin/generate_keys -p)" != "$(/usr/libexec/PlistBuddy -c "Print SUPublicEDKey" Resources/Info.plist)" ]]; then
    echo "The update key in the login keychain is not the one in Resources/Info.plist." >&2
    exit 1
fi
staging="$(mktemp -d)"
trap 'rm -rf "$staging"' EXIT
ditto build/Flare.app "$staging/Flare.app"
ln -s /Applications "$staging/Applications"
dmg="build/Flare-$version.dmg"
rm -f "$dmg"
hdiutil create -volname Flare -srcfolder "$staging" -format UDZO -quiet "$dmg"
codesign --force --sign "$identity" --timestamp "$dmg"
xcrun notarytool submit "$dmg" --keychain-profile "$profile" --wait
xcrun stapler staple "$dmg"
spctl --assess --type open --context context:primary-signature --verbose "$dmg"
# signs the dmg with the update key in the login keychain, the release carries this entry and the feed is built from it
signature="$(.build/artifacts/sparkle/Sparkle/bin/sign_update "$dmg")"
build="$(/usr/libexec/PlistBuddy -c "Print CFBundleVersion" Resources/Info.plist)"
minimum="$(/usr/libexec/PlistBuddy -c "Print LSMinimumSystemVersion" Resources/Info.plist)"
# versions such as 1.1.0-beta.1 only reach people who asked for betas
channel=""
[[ "$version" == *-* ]] && channel="
      <sparkle:channel>beta</sparkle:channel>"
cat > build/appcast-item.xml <<ITEM
    <item>
      <title>$version</title>
      <pubDate>$(LC_ALL=C date -u '+%a, %d %b %Y %H:%M:%S +0000')</pubDate>
      <sparkle:version>$build</sparkle:version>
      <sparkle:shortVersionString>$version</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>$minimum</sparkle:minimumSystemVersion>
      <sparkle:hardwareRequirements>arm64</sparkle:hardwareRequirements>$channel
      <link>https://github.com/Ammaar-Alam/Flare/releases/tag/$version</link>
      <enclosure url="https://github.com/Ammaar-Alam/Flare/releases/download/$version/Flare-$version.dmg" type="application/octet-stream" $signature/>
    </item>
ITEM
echo "$dmg"
echo "Attach $dmg and build/appcast-item.xml to a release tagged $version; publishing it updates the feed"

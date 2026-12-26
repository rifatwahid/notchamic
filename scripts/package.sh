#!/bin/bash
# Builds dist/Notchamic-<version>.dmg, for Apple silicon and Intel, its checksum, and the update feed docs/appcast.xml.
# A release needs the first two and dist/Notchamic.dmg. Push the feed after the release is on GitHub: installed copies
# download from there.
set -euo pipefail
cd "$(dirname "$0")/.."

unset DEBUG_HOOKS
UNIVERSAL=1 scripts/build.sh
# An ad-hoc signature is different every time, and everybody would have to grant all permissions again.
if codesign -dv build/Notchamic.app 2>&1 | grep -q "Signature=adhoc"; then
    echo "Not packaged: sign with a certificate (see the README)."
    exit 1
fi
VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Resources/Info.plist)"
DMG="Notchamic-$VERSION.dmg"

STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
cp -R build/Notchamic.app "$STAGE/"
ln -s /Applications "$STAGE/Applications"

mkdir -p dist
rm -f "dist/$DMG"
hdiutil create -quiet -volname "Notchamic $VERSION" -srcfolder "$STAGE" -fs HFS+ -format UDZO "dist/$DMG"
# The same file under a fixed name, for the download link on the website.
cp "dist/$DMG" dist/Notchamic.dmg
(cd dist && shasum -a 256 "$DMG" > "$DMG.sha256")
echo "Built dist/$DMG"
scripts/appcast.sh

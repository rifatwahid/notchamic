#!/bin/bash
# Builds dist/Notchamic-<version>.dmg, for Apple silicon and Intel, and its checksum.
# A release needs these and dist/Notchamic.dmg.
set -euo pipefail
cd "$(dirname "$0")/.."

UNIVERSAL=1 scripts/build.sh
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

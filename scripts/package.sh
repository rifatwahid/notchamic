#!/bin/bash
# Builds dist/Notchamic.dmg, for Apple silicon and Intel, and the update feed docs/appcast.xml.
# A release has only that file: its address on GitHub already holds the version. Push the feed after the release is on
# GitHub, because installed copies download from there.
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

STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
cp -R build/Notchamic.app "$STAGE/"
ln -s /Applications "$STAGE/Applications"

mkdir -p dist
hdiutil create -quiet -ov -volname "Notchamic $VERSION" -srcfolder "$STAGE" -fs HFS+ -format UDZO dist/Notchamic.dmg
echo "Built dist/Notchamic.dmg ($VERSION)"
shasum -a 256 dist/Notchamic.dmg
scripts/appcast.sh

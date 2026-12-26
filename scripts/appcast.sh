#!/bin/bash
# Signs dist/Notchamic-<version>.dmg and writes docs/appcast.xml, where installed copies look for a new version.
# `scripts/package.sh` runs it. Publish the release on GitHub first, then push docs/appcast.xml.
#
# The private key is in the login keychain of the Mac that makes the releases (Sparkle's `generate_keys --account
# notchamic`). Without it, installed copies accept no update any more, so keep a backup of it.
set -euo pipefail
cd "$(dirname "$0")/.."

PLIST="${PLIST:-Resources/Info.plist}"
VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$PLIST")"
BUILD="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$PLIST")"
MINIMUM="$(/usr/libexec/PlistBuddy -c 'Print :LSMinimumSystemVersion' "$PLIST")"
DMG="${DMG:-dist/Notchamic-$VERSION.dmg}"
OUT="${OUT:-docs/appcast.xml}"
URL="${URL:-https://github.com/rifatwahid/notchamic/releases/download/v$VERSION/Notchamic-$VERSION.dmg}"
SIGN=".build/artifacts/sparkle/Sparkle/bin/sign_update"

# What is new, from the part of CHANGELOG.md about this version.
NOTES="$(awk -v v="$VERSION" '/^## /{on = ($2 == v); next} on' CHANGELOG.md)"
if [ -z "${NOTES//[[:space:]]/}" ]; then
    echo "CHANGELOG.md says nothing about $VERSION."
    exit 1
fi
case "$NOTES" in *']]>'*) echo "CHANGELOG.md must not contain ]]>"; exit 1 ;; esac

# Prints sparkle:edSignature="…" length="…"
SIGNATURE="$("$SIGN" --account notchamic "$DMG")"
cat > "$OUT" <<XML
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
    <channel>
        <title>Notchamic</title>
        <item>
            <title>$VERSION</title>
            <pubDate>$(LC_ALL=C date -u '+%a, %d %b %Y %H:%M:%S +0000')</pubDate>
            <link>https://rifatwahid.github.io/notchamic/</link>
            <sparkle:version>$BUILD</sparkle:version>
            <sparkle:shortVersionString>$VERSION</sparkle:shortVersionString>
            <sparkle:minimumSystemVersion>$MINIMUM</sparkle:minimumSystemVersion>
            <description sparkle:format="markdown"><![CDATA[$NOTES]]></description>
            <enclosure url="$URL" type="application/octet-stream" $SIGNATURE/>
        </item>
    </channel>
</rss>
XML
# The feed itself is signed too, so nobody can offer an old version or change the text.
"$SIGN" --account notchamic "$OUT" > /dev/null
"$SIGN" --account notchamic --verify "$OUT" > /dev/null
echo "Wrote $OUT for $VERSION ($BUILD)"

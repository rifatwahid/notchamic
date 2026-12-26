#!/bin/bash
# Builds build/Notchamic.app.
#   scripts/build.sh                        release build for this Mac
#   UNIVERSAL=1 scripts/build.sh            for Apple silicon and Intel
#   DEBUG_HOOKS=1 scripts/build.sh          with logging and test hooks, never for a release
#   SIGN_IDENTITY="Name" scripts/build.sh   sign with a stable identity so macOS keeps
#                                           the privacy grants across rebuilds
set -euo pipefail
cd "$(dirname "$0")/.."

CONFIG="${CONFIG:-release}"
MINIMUM="14.0"
SCRATCH=".build"
if [ -n "${DEBUG_HOOKS:-}" ]; then SCRATCH=".build/debug-hooks"; fi

# Builds for one processor type and prints the folder with the programs.
build() {
    local options=(-c "$CONFIG" --build-system native --triple "$1-apple-macosx$MINIMUM" --scratch-path "$SCRATCH")
    if [ -n "${DEBUG_HOOKS:-}" ]; then options+=(-Xswiftc -DDEBUG_HOOKS); fi
    # `set -e` does not reach into a function that is called with `||`, hence the explicit return.
    swift build "${options[@]}" 2>&1 | { grep -v "build-system native' has been deprecated" || true; } >&2 || return 1
    echo "$(swift build "${options[@]}" --show-bin-path 2>/dev/null)"
}

if [ -n "${UNIVERSAL:-}" ]; then ARCHS=(arm64 x86_64); else ARCHS=("$(uname -m)"); fi
FOLDERS=()
for arch in "${ARCHS[@]}"; do
    folder="$(build "$arch")" || { echo "build failed"; exit 1; }
    FOLDERS+=("$folder")
done

APP="build/Notchamic.app"
rm -rf "$APP"
UPDATER="$APP/Contents/Helpers/Notchamic Updater.app"
SPARKLE="$UPDATER/Contents/Frameworks/Sparkle.framework"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$UPDATER/Contents/MacOS" "$UPDATER/Contents/Resources" "$UPDATER/Contents/Frameworks"
lipo -create "${FOLDERS[@]/%//Notchamic}" -output "$APP/Contents/MacOS/Notchamic"
lipo -create "${FOLDERS[@]/%//NotchamicUpdater}" -output "$UPDATER/Contents/MacOS/NotchamicUpdater"
# Debug information holds the folders of the Mac that built it.
strip -S -x "$APP/Contents/MacOS/Notchamic" "$UPDATER/Contents/MacOS/NotchamicUpdater"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/Updater-Info.plist "$UPDATER/Contents/Info.plist"

# Sparkle, without what only sandboxed apps and developers need.
cp -R "${FOLDERS[0]}/Sparkle.framework" "$SPARKLE"
rm -rf "${SPARKLE:?}"/{Headers,PrivateHeaders,Modules,XPCServices} "${SPARKLE:?}"/Versions/B/{Headers,PrivateHeaders,Modules,XPCServices}
install -m 644 "$SCRATCH/checkouts/Sparkle/LICENSE" "$UPDATER/Contents/Resources/Sparkle License.txt"

WORK="$(mktemp -d)"
trap 'rm -rf "${WORK:?}"' EXIT
ICONSET="$WORK/AppIcon.iconset"
swift scripts/make_icon.swift Resources/logo.svg "$ICONSET"
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"
cp "$APP/Contents/Resources/AppIcon.icns" "$UPDATER/Contents/Resources/AppIcon.icns"

# Prefer the stable local "Notchamic Dev" certificate so privacy grants survive rebuilds.
if [ -z "${SIGN_IDENTITY:-}" ]; then
    SIGN_IDENTITY="-"
    if grep -q '"Notchamic Dev"' <<< "$(security find-identity -p codesigning)"; then SIGN_IDENTITY="Notchamic Dev"; fi
fi
# From the inside out. Only the updater may load Sparkle; it has no permissions that other programs could misuse.
for part in "$SPARKLE/Versions/B/Autoupdate" "$SPARKLE/Versions/B/Updater.app" "$SPARKLE"; do
    codesign --force --sign "$SIGN_IDENTITY" --options runtime "$part"
done
codesign --force --sign "$SIGN_IDENTITY" --options runtime --entitlements Resources/Updater.entitlements "$UPDATER"
# The hardened runtime keeps other programs from loading code into the app and using its permissions.
codesign --force --sign "$SIGN_IDENTITY" --identifier com.notchamic.app \
    --options runtime --entitlements Resources/Notchamic.entitlements "$APP"
echo "Signed with: $SIGN_IDENTITY"
echo "Built $APP ($(lipo -archs "$APP/Contents/MacOS/Notchamic"))"

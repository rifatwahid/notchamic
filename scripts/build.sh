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

# Builds for one processor type and prints where the program is.
build() {
    local options=(-c "$CONFIG" --build-system native --triple "$1-apple-macosx$MINIMUM")
    if [ -n "${DEBUG_HOOKS:-}" ]; then options+=(-Xswiftc -DDEBUG_HOOKS --scratch-path .build/debug-hooks); fi
    # `set -e` does not reach into a function that is called with `||`, hence the explicit return.
    swift build "${options[@]}" 2>&1 | { grep -v "build-system native' has been deprecated" || true; } >&2 || return 1
    echo "$(swift build "${options[@]}" --show-bin-path 2>/dev/null)/Notchamic"
}

if [ -n "${UNIVERSAL:-}" ]; then ARCHS=(arm64 x86_64); else ARCHS=("$(uname -m)"); fi
BINARIES=()
for arch in "${ARCHS[@]}"; do
    binary="$(build "$arch")" || { echo "build failed"; exit 1; }
    BINARIES+=("$binary")
done

APP="build/Notchamic.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
lipo -create "${BINARIES[@]}" -output "$APP/Contents/MacOS/Notchamic"
# Debug information holds the folders of the Mac that built it.
strip -S -x "$APP/Contents/MacOS/Notchamic"
cp Resources/Info.plist "$APP/Contents/Info.plist"

WORK="$(mktemp -d)"
trap 'rm -rf "${WORK:?}"' EXIT
ICONSET="$WORK/AppIcon.iconset"
swift scripts/make_icon.swift Resources/logo.svg "$ICONSET"
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"

# Prefer the stable local "Notchamic Dev" certificate so privacy grants survive rebuilds.
if [ -z "${SIGN_IDENTITY:-}" ]; then
    SIGN_IDENTITY="-"
    if grep -q '"Notchamic Dev"' <<< "$(security find-identity -p codesigning)"; then SIGN_IDENTITY="Notchamic Dev"; fi
fi
# The hardened runtime keeps other programs from loading code into the app and using its permissions.
codesign --force --sign "$SIGN_IDENTITY" --identifier com.notchamic.app \
    --options runtime --entitlements Resources/Notchamic.entitlements "$APP"
echo "Signed with: $SIGN_IDENTITY"
echo "Built $APP ($(lipo -archs "$APP/Contents/MacOS/Notchamic"))"

#!/bin/bash
# Package S-Shot.app into a drag-to-install Universal DMG for sharing with other Macs.
# Usage: scripts/package-dmg.sh   -> ./build/S-Shot-<version>.dmg + ./build/SHA256SUMS.txt
# Set SSHOT_UNIVERSAL=0 to build for the host architecture only.
set -euo pipefail
cd "$(dirname "$0")/.."

SSHOT_UNIVERSAL="${SSHOT_UNIVERSAL:-1}"
SSHOT_UNIVERSAL="$SSHOT_UNIVERSAL" scripts/build-app.sh release

APP="build/S-Shot.app"
VERSION="$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$APP/Contents/Info.plist")"
DMG="build/S-Shot-$VERSION.dmg"

STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
# ditto preserves the code signature and extended attributes; cp -R can break them.
ditto "$APP" "$STAGE/S-Shot.app"
ln -s /Applications "$STAGE/Applications"
codesign --verify --strict "$STAGE/S-Shot.app"

rm -f "$DMG"
hdiutil create -volname "S-Shot $VERSION" -srcfolder "$STAGE" -ov -format UDZO "$DMG"
hdiutil verify "$DMG"
(cd build && shasum -a 256 "S-Shot-$VERSION.dmg" > SHA256SUMS.txt)
echo "Built $DMG ($(lipo -archs "$APP/Contents/MacOS/S-Shot"))"
cat build/SHA256SUMS.txt

#!/bin/bash
# Package S-Shot.app into a drag-to-install DMG for sharing with other Macs.
# Usage: scripts/package-dmg.sh   -> ./build/S-Shot-<version>.dmg
# The app is signed with the local self-signed identity (see build-app.sh), so recipients
# must approve it once in System Settings > Privacy & Security ("Open Anyway").
set -euo pipefail
cd "$(dirname "$0")/.."

scripts/build-app.sh release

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
echo "Built $DMG ($(lipo -archs "$APP/Contents/MacOS/S-Shot"))"

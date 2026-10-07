#!/bin/bash
# Build S-Shot.app (menu-bar app) from the SwiftPM executable.
# Usage: scripts/build-app.sh [release|debug]   -> ./build/S-Shot.app
set -euo pipefail
cd "$(dirname "$0")/.."

CONFIG="${1:-release}"
swift build -c "$CONFIG"
BIN="$(swift build -c "$CONFIG" --show-bin-path)/SShotApp"

APP="build/S-Shot.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp "$BIN" "$APP/Contents/MacOS/S-Shot"

cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>S-Shot</string>
    <key>CFBundleDisplayName</key><string>S-Shot</string>
    <key>CFBundleIdentifier</key><string>com.sshot.app</string>
    <key>CFBundleExecutable</key><string>S-Shot</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>0.1.0</string>
    <key>CFBundleVersion</key><string>1</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>LSUIElement</key><true/>
    <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST

# A fixed local identity keeps the designated requirement stable across rebuilds, so the Screen
# Recording permission survives. Ad-hoc signing pins it to the cdhash, which changes every build.
IDENTITY="S-Shot Local Signing"
if security find-certificate -c "$IDENTITY" >/dev/null 2>&1; then
    codesign --force --sign "$IDENTITY" "$APP"
else
    codesign --force --sign - "$APP"
    echo "Note: ad-hoc signed; Screen Recording must be re-granted after each build."
    echo "      Run scripts/create-signing-cert.sh once to avoid that."
fi
echo "Built $APP"
codesign -d -r- "$APP" 2>&1 | grep designated

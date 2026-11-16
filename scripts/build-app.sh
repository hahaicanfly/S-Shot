#!/bin/bash
# Build S-Shot.app (menu-bar app) from the SwiftPM executable.
# Usage: scripts/build-app.sh [release|debug]   -> ./build/S-Shot.app
set -euo pipefail
cd "$(dirname "$0")/.."

CONFIG="${1:-release}"
# Keep in sync with SShotCore.CoreInfo.version.
VERSION="1.0.0"
swift build -c "$CONFIG"
BIN="$(swift build -c "$CONFIG" --show-bin-path)/SShotApp"

APP="build/S-Shot.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/S-Shot"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
# F-014: each target's localized text is a SwiftPM resource bundle; Bundle.module looks in Contents/Resources.
for bundle in "$(dirname "$BIN")"/*.bundle; do cp -R "$bundle" "$APP/Contents/Resources/"; done

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>S-Shot</string>
    <key>CFBundleDisplayName</key><string>S-Shot</string>
    <key>CFBundleIdentifier</key><string>com.sshot.app</string>
    <key>CFBundleExecutable</key><string>S-Shot</string>
    <key>CFBundleDevelopmentRegion</key><string>en</string>
    <key>CFBundleLocalizations</key><array><string>en</string><string>zh-Hant</string></array>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>CFBundleShortVersionString</key><string>${VERSION}</string>
    <key>CFBundleVersion</key><string>1</string>
    <key>LSMinimumSystemVersion</key><string>15.0</string>
    <key>LSUIElement</key><true/>
    <key>NSHighResolutionCapable</key><true/>
    <!-- F-022: listed under "Open With" for any image, never the default app (Alternate rank). -->
    <key>CFBundleDocumentTypes</key>
    <array>
        <dict>
            <key>CFBundleTypeName</key><string>Image</string>
            <key>CFBundleTypeRole</key><string>Viewer</string>
            <key>LSHandlerRank</key><string>Alternate</string>
            <key>LSItemContentTypes</key><array><string>public.image</string></array>
        </dict>
    </array>
</dict>
</plist>
PLIST

# A fixed local identity keeps the designated requirement stable across rebuilds, so the Screen
# Recording permission survives. Ad-hoc signing pins it to the cdhash, which changes every build.
IDENTITY="S-Shot Local Signing"
# Pin by SHA-1 of an identity whose name matches exactly and that has its private key:
# `find-certificate -c` and `codesign --sign <name>` both match substrings.
# (Untrusted by design, so no -v: the self-signed certificate is not added to trust settings.)
HASHES="$(security find-identity -p codesigning | grep -F "\"$IDENTITY\"" | awk '{print $2}' | sort -u)"
if [ "$(printf '%s' "$HASHES" | grep -c .)" -gt 1 ]; then
    echo "error: more than one \"$IDENTITY\" identity; remove extras with security delete-identity -Z <SHA1>" >&2
    exit 1
elif [ -n "$HASHES" ]; then
    codesign --force --sign "$HASHES" "$APP"
else
    codesign --force --sign - "$APP"
    echo "Note: ad-hoc signed; Screen Recording must be re-granted after each build."
    echo "      Run scripts/create-signing-cert.sh once to avoid that."
fi
echo "Built $APP"
codesign -d -r- "$APP" 2>&1 | grep designated

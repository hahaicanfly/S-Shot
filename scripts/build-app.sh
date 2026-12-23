#!/bin/bash
# Build S-Shot.app (menu-bar app) from the SwiftPM executable.
# Usage: scripts/build-app.sh [release|debug] [--universal] -> ./build/S-Shot.app
# Version: SSHOT_VERSION, else the latest vX.Y.Z tag, else 0.0.0.
# Build number: SSHOT_BUILD, else the commit count, else 1.
# Universal: set SSHOT_UNIVERSAL=1 (or pass --universal) to build arm64 + x86_64.
# Signing: SSHOT_SIGN_IDENTITY (default "S-Shot Local Signing"); set SSHOT_HARDENED_RUNTIME=1
# for Developer ID + notarization, and SSHOT_REQUIRE_SIGNING=1 to forbid ad-hoc fallback.
set -euo pipefail
cd "$(dirname "$0")/.."

CONFIG="release"
UNIVERSAL="${SSHOT_UNIVERSAL:-0}"
for arg in "$@"; do
    case "$arg" in
        release|debug) CONFIG="$arg" ;;
        --universal) UNIVERSAL=1 ;;
        *)
            echo "usage: $0 [release|debug] [--universal]" >&2
            exit 1
            ;;
    esac
done

BUNDLE_ID="com.sshot.app"
TAG="$(git describe --tags --match 'v[0-9]*' --abbrev=0 2>/dev/null || true)"
VERSION="${SSHOT_VERSION:-${TAG#v}}"
VERSION="${VERSION:-0.0.0}"
if ! [[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
    echo "error: version \"$VERSION\" is not X.Y.Z" >&2
    exit 1
fi
BUILD="${SSHOT_BUILD:-$(git rev-list --count HEAD 2>/dev/null || true)}"
BUILD="${BUILD:-1}"
if ! [[ "$BUILD" =~ ^[0-9]+$ ]]; then
    echo "error: build number \"$BUILD\" is not an integer" >&2
    exit 1
fi

if [ "$UNIVERSAL" = "1" ]; then
    swift build -c "$CONFIG" --arch arm64 --arch x86_64
    BIN_DIR="$(swift build -c "$CONFIG" --arch arm64 --arch x86_64 --show-bin-path)"
else
    swift build -c "$CONFIG"
    BIN_DIR="$(swift build -c "$CONFIG" --show-bin-path)"
fi
BIN="$BIN_DIR/SShotApp"

APP="build/S-Shot.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/S-Shot"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
# F-014: each target's localized text is a SwiftPM resource bundle; Bundle.module looks in Contents/Resources.
for bundle in "$BIN_DIR"/*.bundle; do cp -R "$bundle" "$APP/Contents/Resources/"; done

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>S-Shot</string>
    <key>CFBundleDisplayName</key><string>S-Shot</string>
    <key>CFBundleIdentifier</key><string>${BUNDLE_ID}</string>
    <key>CFBundleExecutable</key><string>S-Shot</string>
    <key>CFBundleDevelopmentRegion</key><string>en</string>
    <key>CFBundleLocalizations</key><array><string>en</string><string>zh-Hant</string></array>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>CFBundleShortVersionString</key><string>${VERSION}</string>
    <key>CFBundleVersion</key><string>${BUILD}</string>
    <key>LSMinimumSystemVersion</key><string>15.0</string>
    <key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
    <key>LSUIElement</key><true/>
    <key>NSHighResolutionCapable</key><true/>
    <key>NSHumanReadableCopyright</key><string>Copyright © 2026 hahaicanfly. Released under the MIT License.</string>
    <key>NSScreenCaptureUsageDescription</key><string>S-Shot needs Screen Recording permission to capture screenshots, scroll captures, and screen recordings.</string>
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

# A fixed identity keeps the designated requirement stable across rebuilds, so the Screen
# Recording permission survives. Ad-hoc signing pins it to the cdhash, which changes every build.
IDENTITY="${SSHOT_SIGN_IDENTITY:-S-Shot Local Signing}"
# Pin by SHA-1 of an identity whose name matches exactly and that has its private key:
# `find-certificate -c` and `codesign --sign <name>` both match substrings.
HASHES="$(security find-identity -p codesigning | { grep -F "\"$IDENTITY\"" || true; } | awk '{print $2}' | sort -u)"
COUNT="$(printf '%s' "$HASHES" | grep -c . || true)"
if [ "$COUNT" -gt 1 ]; then
    echo "error: more than one \"$IDENTITY\" identity; remove extras with security delete-identity -Z <SHA1>" >&2
    exit 1
elif [ -n "$HASHES" ]; then
    if [ "${SSHOT_HARDENED_RUNTIME:-0}" = "1" ]; then
        codesign --force --options runtime --timestamp --sign "$HASHES" "$APP"
    else
        codesign --force --sign "$HASHES" "$APP"
    fi
elif [ "${SSHOT_REQUIRE_SIGNING:-0}" = "1" ]; then
    echo "error: signing identity \"$IDENTITY\" not found and SSHOT_REQUIRE_SIGNING=1" >&2
    exit 1
else
    codesign --force --sign - "$APP"
    echo "Note: ad-hoc signed; Screen Recording must be re-granted after each build."
    echo "      Run scripts/create-signing-cert.sh once to avoid that."
fi
echo "Built $APP ($VERSION+$BUILD, archs: $(lipo -archs "$APP/Contents/MacOS/S-Shot"))"
codesign -d -r- "$APP" 2>&1 | grep designated || true

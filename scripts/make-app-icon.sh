#!/bin/bash
# Build Resources/AppIcon.icns from a square source image.
# Usage: scripts/make-app-icon.sh Resources/AppIcon-source.jpeg
# The artwork is placed inside the macOS app-icon shape (824pt rounded rect centred on a
# 1024pt canvas) so it sits at the same size as other icons in the Dock and Finder.
set -euo pipefail
cd "$(dirname "$0")/.."

SRC="${1:?usage: scripts/make-app-icon.sh <source-image>}"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

cat > "$WORK/mask.swift" <<'SWIFT'
import AppKit
let args = CommandLine.arguments
guard let src = NSImage(contentsOfFile: args[1]) else { fatalError("cannot read \(args[1])") }
let canvas = 1024, body: CGFloat = 824, radius: CGFloat = 185
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: canvas, pixelsHigh: canvas,
                           bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                           colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
let inset = (CGFloat(canvas) - body) / 2
let rect = NSRect(x: inset, y: inset, width: body, height: body)
let shape = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
shape.addClip()
// The source art is a black square with corner brackets at its very edge; inset it on a
// black body so the rounded mask does not cut the brackets off.
NSColor.black.setFill()
shape.fill()
src.draw(in: rect.insetBy(dx: body * 0.06, dy: body * 0.06))
NSGraphicsContext.restoreGraphicsState()
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: args[2]))
SWIFT
swift "$WORK/mask.swift" "$SRC" "$WORK/icon_1024.png"

SET="$WORK/AppIcon.iconset"
mkdir -p "$SET"
for size in 16 32 128 256 512; do
    sips -z $size $size "$WORK/icon_1024.png" --out "$SET/icon_${size}x${size}.png" >/dev/null
    sips -z $((size * 2)) $((size * 2)) "$WORK/icon_1024.png" --out "$SET/icon_${size}x${size}@2x.png" >/dev/null
done
mkdir -p Resources
iconutil -c icns "$SET" -o Resources/AppIcon.icns
echo "Built Resources/AppIcon.icns"

#!/bin/bash
# Rebuilds Resources/AppIcon.icns from Resources/AppIcon.svg.
# Edit Resources/AppIcon.svg in Illustrator, then run this script to regenerate.
# Requires rsvg-convert (librsvg) and iconutil (macOS SDK).
set -euo pipefail

cd "$(dirname "$0")/.."

svg=Resources/AppIcon.svg
set=Resources/AppIcon.iconset
rm -rf "$set"
mkdir -p "$set"

# macOS app icon pixel sizes per standard iconset naming.
rsvg-convert -w 16 -h 16 "$svg" -o "$set/icon_16x16.png"
rsvg-convert -w 32 -h 32 "$svg" -o "$set/icon_16x16@2x.png"
rsvg-convert -w 32 -h 32 "$svg" -o "$set/icon_32x32.png"
rsvg-convert -w 64 -h 64 "$svg" -o "$set/icon_32x32@2x.png"
rsvg-convert -w 128 -h 128 "$svg" -o "$set/icon_128x128.png"
rsvg-convert -w 256 -h 256 "$svg" -o "$set/icon_128x128@2x.png"
rsvg-convert -w 256 -h 256 "$svg" -o "$set/icon_256x256.png"
rsvg-convert -w 512 -h 512 "$svg" -o "$set/icon_256x256@2x.png"
rsvg-convert -w 512 -h 512 "$svg" -o "$set/icon_512x512.png"
rsvg-convert -w 1024 -h 1024 "$svg" -o "$set/icon_512x512@2x.png"
rsvg-convert -w 1024 -h 1024 "$svg" -o "$set/icon_1024x1024.png"

iconutil -c icns "$set" -o Resources/AppIcon.icns
rm -rf "$set"
echo "Wrote Resources/AppIcon.icns"

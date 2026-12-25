#!/bin/bash
# Builds TextEncoder: tests, release build, app bundle, ad-hoc signature.
# Run from the TextEncoder folder: ./scripts/build.sh

set -euo pipefail

cd "$(dirname "$0")/.."

echo "== Running tests"
swift test

echo "== Building release"
swift build -c release

rm -rf dist
app=dist/TextEncoder.app
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"

cp .build/release/TextEncoder "$app/Contents/MacOS/TextEncoder"
# Drop the symbol table before signing; roughly halves the executable size.
strip "$app/Contents/MacOS/TextEncoder"
cp Resources/Info.plist "$app/Contents/Info.plist"

# Generate the app icon if it was not committed (binary assets stay out of the repo).
if [[ ! -f Resources/AppIcon.icns ]]; then
  scripts/make-icon-from-svg.sh
fi
cp Resources/AppIcon.icns "$app/Contents/Resources/AppIcon.icns"
printf 'APPL????' > "$app/Contents/PkgInfo"

echo "== Signing (ad-hoc)"
codesign --force --sign - "$app"

echo "== Bundle checks"
codesign --verify --deep "$app"
plutil -lint "$app/Contents/Info.plist"

echo "Done: $app"

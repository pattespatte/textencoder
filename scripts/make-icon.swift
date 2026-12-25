#!/bin/bash
# Draws the TextEncoder app icon into Resources/AppIcon.icns.
# Requires AppKit (macOS only) and `iconutil` from the macOS SDK.

set -euo pipefail

cd "$(dirname "$0")/.."

set=Resources/AppIcon.iconset
rm -rf "$set"
mkdir -p "$set"

cat > /tmp/draw-icon.swift <<'SWIFT'
import AppKit

let base: CGFloat = 1024
// Flat background color: gradients make every PNG large, which bloats AppIcon.icns.
let background = NSColor(red: 0.08, green: 0.50, blue: 1.0, alpha: 1)

func draw(_ side: CGFloat) -> NSImage {
    let image = NSImage(size: NSSize(width: side, height: side))
    image.lockFocus()
    let rect = NSRect(x: 0, y: 0, width: side, height: side)
    // Rounded app icon background — flat fill so each PNG compresses tightly.
    let path = NSBezierPath(roundedRect: rect, xRadius: side * 0.20, yRadius: side * 0.20)
    background.setFill()
    path.fill()

    // Folded document corner (top right).
    let fold = side * 0.22
    let corner = NSBezierPath()
    corner.move(to: NSPoint(x: side - fold, y: side))
    corner.line(to: NSPoint(x: side, y: side))
    corner.line(to: NSPoint(x: side, y: side - fold))
    NSColor.white.withAlphaComponent(0.18).setFill()
    corner.fill()

    // The letters.
    let attrs: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: side * 0.52, weight: .bold),
        .foregroundColor: NSColor.white,
    ]
    NSAttributedString(string: "T", attributes: attrs)
        .draw(at: NSPoint(x: side * 0.12, y: side * 0.20))
    NSAttributedString(string: "E", attributes: attrs)
        .draw(at: NSPoint(x: side * 0.60, y: side * 0.20))

    image.unlockFocus()
    return image
}

let sizes: [(CGFloat, String)] = [
    (16, "icon_16x16.png"), (32, "icon_16x16@2x.png"),
    (32, "icon_32x32.png"), (64, "icon_32x32@2x.png"),
    (128, "icon_128x128.png"), (256, "icon_128x128@2x.png"),
    (256, "icon_256x256.png"), (512, "icon_256x256@2x.png"),
    (512, "icon_512x512.png"), (1024, "icon_512x512@2x.png"),
    (1024, "icon_1024x1024.png"),
]

let fileManager = FileManager.default
for (side, name) in sizes {
    let image = draw(side)
    guard let tiff = image.tiffRepresentation,
          let bitmap = NSBitmapImageRep(data: tiff),
          let png = bitmap.representation(using: .png, properties: [:]) else {
        fatalError("could not render \(name)")
    }
    try png.write(to: URL(fileURLWithPath: "\(ProcessInfo.processInfo.environment["ICONSET"]!)/\(name)"))
}
SWIFT

ICONSET="$PWD/$set" swift /tmp/draw-icon.swift
iconutil -c icns "$set" -o Resources/AppIcon.icns
rm -rf "$set"
echo "Wrote Resources/AppIcon.icns"

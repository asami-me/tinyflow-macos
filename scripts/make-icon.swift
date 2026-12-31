// SPDX-License-Identifier: GPL-3.0-or-later
// Generates the TinyFlow app icon iconset programmatically (no committed binary artwork).

import AppKit
import Foundation

guard CommandLine.arguments.count >= 2 else {
    fputs("usage: swift make-icon.swift <output.iconset>\n", stderr)
    exit(2)
}

let outputDirectory = CommandLine.arguments[1]
let fm = FileManager.default
try? fm.removeItem(atPath: outputDirectory)
try fm.createDirectory(atPath: outputDirectory, withIntermediateDirectories: true)

let variants: [(name: String, pixels: Int)] = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024),
]

for variant in variants {
    let size = variant.pixels
    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)
    else { continue }
    rep.size = NSSize(width: size, height: size)
    NSGraphicsContext.saveGraphicsState()
    guard let context = NSGraphicsContext(bitmapImageRep: rep) else { continue }
    NSGraphicsContext.current = context
    context.shouldAntialias = true

    let s = CGFloat(size)
    let bounds = NSRect(x: 0, y: 0, width: s, height: s)
    let inset = s * 0.055
    let shape = NSBezierPath(
        roundedRect: bounds.insetBy(dx: inset, dy: inset),
        xRadius: s * 0.22, yRadius: s * 0.22)
    let gradient = NSGradient(
        starting: NSColor(srgbRed: 0x24 / 255.0, green: 0x25 / 255.0, blue: 0x22 / 255.0, alpha: 1),
        ending: NSColor(srgbRed: 0x14 / 255.0, green: 0x15 / 255.0, blue: 0x13 / 255.0, alpha: 1))
    gradient?.draw(in: shape, angle: -90)

    // Subtle top inner highlight matching TinyFlow's dark charcoal icon identity.
    NSColor.white.withAlphaComponent(0.12).setStroke()
    shape.lineWidth = max(1, s * 0.012)
    shape.stroke()

    let bars: [CGFloat] = [0.30, 0.58, 0.90, 0.54, 0.30]
    let barWidth = s * 0.072
    let gap = s * 0.048
    let total = CGFloat(bars.count) * barWidth + CGFloat(bars.count - 1) * gap
    let startX = (s - total) / 2
    for (index, heightFactor) in bars.enumerated() {
        let height = s * 0.52 * heightFactor
        let rect = NSRect(
            x: startX + CGFloat(index) * (barWidth + gap),
            y: (s - height) / 2,
            width: barWidth, height: height)
        NSColor(srgbRed: 0xDA / 255.0, green: 0xFA / 255.0, blue: 0x87 / 255.0, alpha: 1).setFill()
        NSBezierPath(roundedRect: rect, xRadius: barWidth / 2, yRadius: barWidth / 2).fill()
    }

    NSGraphicsContext.restoreGraphicsState()
    if let png = rep.representation(using: .png, properties: [:]) {
        try png.write(to: URL(fileURLWithPath: outputDirectory).appendingPathComponent(variant.name))
    }
}

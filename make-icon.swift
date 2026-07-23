#!/usr/bin/env swift
// Generates AppIcon.icns from a programmatic design.
// Usage: swift make-icon.swift  (run from the quay dir)

import AppKit
import Foundation

let here    = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let iconset = here.appendingPathComponent("AppIcon.iconset")
try? FileManager.default.removeItem(at: iconset)
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)

let sizes: [(String, Int)] = [
    ("icon_16x16", 16), ("icon_16x16@2x", 32),
    ("icon_32x32", 32), ("icon_32x32@2x", 64),
    ("icon_128x128", 128), ("icon_128x128@2x", 256),
    ("icon_256x256", 256), ("icon_256x256@2x", 512),
    ("icon_512x512", 512), ("icon_512x512@2x", 1024),
]

func makePNG(size px: Int) -> Data? {
    let pf = CGFloat(px)
    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 32)
    else { return nil }
    rep.size = NSSize(width: pf, height: pf)

    NSGraphicsContext.saveGraphicsState()
    defer { NSGraphicsContext.restoreGraphicsState() }
    guard let ctx = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
    NSGraphicsContext.current = ctx

    // Squircle background: deep-sea vertical gradient.
    let radius = pf * 0.225
    let squircle = NSBezierPath(roundedRect: NSRect(x: 0, y: 0, width: pf, height: pf),
                                xRadius: radius, yRadius: radius)
    squircle.addClip()
    NSGradient(colors: [
        NSColor(red: 0.04, green: 0.32, blue: 0.55, alpha: 1),   // top sky-sea
        NSColor(red: 0.02, green: 0.14, blue: 0.30, alpha: 1),   // deep water
    ])!.draw(in: NSRect(x: 0, y: 0, width: pf, height: pf), angle: -90)

    // Subtle wave lines in the lower third.
    NSColor(white: 1, alpha: 0.10).setStroke()
    for i in 0..<3 {
        let y = pf * (0.16 + 0.055 * CGFloat(i))
        let wave = NSBezierPath()
        wave.move(to: NSPoint(x: pf * 0.08, y: y))
        var x = pf * 0.08
        var up = true
        while x < pf * 0.92 {
            let nx = min(x + pf * 0.14, pf * 0.92)
            wave.curve(to: NSPoint(x: nx, y: y),
                       controlPoint1: NSPoint(x: x + pf * 0.07, y: y + (up ? pf * 0.02 : -pf * 0.02)),
                       controlPoint2: NSPoint(x: x + pf * 0.07, y: y + (up ? pf * 0.02 : -pf * 0.02)))
            x = nx
            up.toggle()
        }
        wave.lineWidth = pf * 0.012
        wave.stroke()
    }

    // The quay: a light dock shelf sitting above the water.
    let shelfY = pf * 0.30
    let shelfH = pf * 0.055
    let shelfRect = NSRect(x: pf * 0.14, y: shelfY, width: pf * 0.72, height: shelfH)
    NSColor(white: 0, alpha: 0.25).setFill()
    NSBezierPath(roundedRect: shelfRect.offsetBy(dx: 0, dy: -pf * 0.015),
                 xRadius: shelfH / 2, yRadius: shelfH / 2).fill()
    NSColor(red: 0.92, green: 0.94, blue: 0.97, alpha: 1).setFill()
    NSBezierPath(roundedRect: shelfRect, xRadius: shelfH / 2, yRadius: shelfH / 2).fill()

    // Pier pilings into the water.
    NSColor(red: 0.75, green: 0.79, blue: 0.85, alpha: 1).setFill()
    for fx in [0.22, 0.48, 0.74] {
        NSBezierPath(roundedRect: NSRect(x: pf * fx, y: pf * 0.14,
                                         width: pf * 0.04, height: shelfY - pf * 0.13),
                     xRadius: pf * 0.015, yRadius: pf * 0.015).fill()
    }

    // Three app tiles "docked" on the shelf.
    let tileW = pf * 0.17
    let gap = pf * 0.045
    let totalW = tileW * 3 + gap * 2
    var tx = (pf - totalW) / 2
    let ty = shelfY + shelfH + pf * 0.025
    let tileColors: [NSColor] = [
        NSColor(red: 1.00, green: 0.58, blue: 0.20, alpha: 1),
        NSColor(red: 0.35, green: 0.82, blue: 0.55, alpha: 1),
        NSColor(red: 0.42, green: 0.62, blue: 1.00, alpha: 1),
    ]
    for color in tileColors {
        let r = NSRect(x: tx, y: ty, width: tileW, height: tileW)
        NSColor(white: 0, alpha: 0.22).setFill()
        NSBezierPath(roundedRect: r.offsetBy(dx: 0, dy: -pf * 0.012),
                     xRadius: tileW * 0.24, yRadius: tileW * 0.24).fill()
        color.setFill()
        NSBezierPath(roundedRect: r, xRadius: tileW * 0.24, yRadius: tileW * 0.24).fill()
        NSColor(white: 1, alpha: 0.28).setFill()
        NSBezierPath(roundedRect: NSRect(x: r.minX + tileW * 0.14, y: r.midY,
                                         width: tileW * 0.72, height: tileW * 0.36),
                     xRadius: tileW * 0.15, yRadius: tileW * 0.15).fill()
        tx += tileW + gap
    }

    // Swap arrows above the tiles — the "switch presets" gesture.
    NSColor(white: 1, alpha: 0.92).setStroke()
    let ay = ty + tileW + pf * 0.10
    let arrow = NSBezierPath()
    let ax0 = pf * 0.34, ax1 = pf * 0.66
    arrow.move(to: NSPoint(x: ax0, y: ay))
    arrow.curve(to: NSPoint(x: ax1, y: ay),
                controlPoint1: NSPoint(x: pf * 0.42, y: ay + pf * 0.09),
                controlPoint2: NSPoint(x: pf * 0.58, y: ay + pf * 0.09))
    arrow.lineWidth = pf * 0.028
    arrow.lineCapStyle = .round
    arrow.stroke()
    // Arrowhead at the right end.
    let head = NSBezierPath()
    head.move(to: NSPoint(x: ax1 - pf * 0.05, y: ay + pf * 0.045))
    head.line(to: NSPoint(x: ax1, y: ay))
    head.line(to: NSPoint(x: ax1 - pf * 0.065, y: ay - pf * 0.02))
    head.lineWidth = pf * 0.028
    head.lineCapStyle = .round
    head.lineJoinStyle = .round
    head.stroke()

    return rep.representation(using: .png, properties: [:])
}

for (name, px) in sizes {
    guard let data = makePNG(size: px) else { continue }
    try data.write(to: iconset.appendingPathComponent("\(name).png"))
}

let proc = Process()
proc.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
proc.arguments = ["-c", "icns", iconset.path, "-o", here.appendingPathComponent("AppIcon.icns").path]
try proc.run()
proc.waitUntilExit()
print("Wrote AppIcon.icns")

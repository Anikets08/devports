#!/usr/bin/env swift
import AppKit
import CoreGraphics
import Foundation

// Renders a crisp macOS AppIcon.icns for Devports using CoreGraphics + iconutil
let args = CommandLine.arguments
let outputDir = args.count > 1 ? args[1] : FileManager.default.currentDirectoryPath + "/assets"

func drawDevportsIcon(size: CGFloat) -> NSImage {
    let image = NSImage(size: NSSize(width: size, height: size))
    image.lockFocus()
    guard let ctx = NSGraphicsContext.current?.cgContext else {
        image.unlockFocus()
        return image
    }

    ctx.setAllowsAntialiasing(true)
    ctx.setShouldAntialias(true)
    ctx.interpolationQuality = .high

    // Flip to top-left coordinate system
    ctx.translateBy(x: 0, y: size)
    ctx.scaleBy(x: 1, y: -1)

    let s = size / 512.0
    let colorSpace = CGColorSpaceCreateDeviceRGB()

    // Standard macOS icon inset
    let cardRect = CGRect(x: 48 * s, y: 48 * s, width: 416 * s, height: 416 * s)
    let cornerRadius = 96 * s
    let squircle = CGPath(roundedRect: cardRect, cornerWidth: cornerRadius, cornerHeight: cornerRadius, transform: nil)

    // Soft outer drop shadow
    ctx.saveGState()
    ctx.setShadow(
        offset: CGSize(width: 0, height: 10 * s),
        blur: 20 * s,
        color: NSColor(red: 0, green: 0, blue: 0, alpha: 0.42).cgColor
    )
    ctx.addPath(squircle)
    ctx.setFillColor(NSColor(red: 0.055, green: 0.075, blue: 0.12, alpha: 1.0).cgColor)
    ctx.fillPath()
    ctx.restoreGState()

    // Clip to squircle
    ctx.saveGState()
    ctx.addPath(squircle)
    ctx.clip()

    // Deep obsidian-navy gradient
    let bgColors = [
        NSColor(red: 0.11, green: 0.148, blue: 0.225, alpha: 1.0).cgColor,
        NSColor(red: 0.058, green: 0.080, blue: 0.130, alpha: 1.0).cgColor,
        NSColor(red: 0.032, green: 0.044, blue: 0.078, alpha: 1.0).cgColor
    ] as CFArray
    if let bgGrad = CGGradient(colorsSpace: colorSpace, colors: bgColors, locations: [0.0, 0.55, 1.0]) {
        ctx.drawLinearGradient(
            bgGrad,
            start: CGPoint(x: 70 * s, y: 48 * s),
            end: CGPoint(x: 440 * s, y: 464 * s),
            options: []
        )
    }

    // Soft top-left ambient teal/sky glow
    let glowColors = [
        NSColor(red: 0.20, green: 0.88, blue: 0.96, alpha: 0.25).cgColor,
        NSColor(red: 0.24, green: 0.90, blue: 0.64, alpha: 0.08).cgColor,
        NSColor(red: 0.0, green: 0.0, blue: 0.0, alpha: 0.0).cgColor
    ] as CFArray
    if let glowGrad = CGGradient(colorsSpace: colorSpace, colors: glowColors, locations: [0.0, 0.48, 1.0]) {
        ctx.drawRadialGradient(
            glowGrad,
            startCenter: CGPoint(x: 160 * s, y: 130 * s),
            startRadius: 0,
            endCenter: CGPoint(x: 205 * s, y: 195 * s),
            endRadius: 270 * s,
            options: []
        )
    }

    // Bottom-right subtle violet glow
    let violetGlowColors = [
        NSColor(red: 0.74, green: 0.60, blue: 1.00, alpha: 0.14).cgColor,
        NSColor(red: 0.0, green: 0.0, blue: 0.0, alpha: 0.0).cgColor
    ] as CFArray
    if let vGrad = CGGradient(colorsSpace: colorSpace, colors: violetGlowColors, locations: [0.0, 1.0]) {
        ctx.drawRadialGradient(
            vGrad,
            startCenter: CGPoint(x: 345 * s, y: 365 * s),
            startRadius: 0,
            endCenter: CGPoint(x: 345 * s, y: 365 * s),
            endRadius: 170 * s,
            options: []
        )
    }

    let sky = NSColor(red: 0.30, green: 0.80, blue: 1.00, alpha: 1.0)
    let cyan = NSColor(red: 0.20, green: 0.88, blue: 0.96, alpha: 1.0)
    let emerald = NSColor(red: 0.24, green: 0.90, blue: 0.64, alpha: 1.0)
    let violet = NSColor(red: 0.74, green: 0.60, blue: 1.00, alpha: 1.0)

    // Geometric "D" port-hub path:
    // Left vertical stem at x=166, from y=148 to y=364, sweeping right into a clean semicircular arc
    let dPath = CGMutablePath()
    dPath.move(to: CGPoint(x: 168 * s, y: 148 * s))
    dPath.addLine(to: CGPoint(x: 236 * s, y: 148 * s))
    dPath.addArc(
        center: CGPoint(x: 236 * s, y: 256 * s),
        radius: 108 * s,
        startAngle: -.pi / 2,
        endAngle: .pi / 2,
        clockwise: false
    )
    dPath.addLine(to: CGPoint(x: 168 * s, y: 364 * s))
    dPath.closeSubpath()

    // Soft glass fill inside the D
    ctx.saveGState()
    ctx.addPath(dPath)
    ctx.setFillColor(NSColor.white.withAlphaComponent(0.04).cgColor)
    ctx.fillPath()
    ctx.restoreGState()

    // Subtle inner signal trace inside the D (represents live port/memory pulse)
    let pulsePath = CGMutablePath()
    pulsePath.move(to: CGPoint(x: 196 * s, y: 268 * s))
    pulsePath.addLine(to: CGPoint(x: 224 * s, y: 268 * s))
    pulsePath.addLine(to: CGPoint(x: 242 * s, y: 224 * s))
    pulsePath.addLine(to: CGPoint(x: 264 * s, y: 288 * s))
    pulsePath.addLine(to: CGPoint(x: 284 * s, y: 256 * s))
    pulsePath.addLine(to: CGPoint(x: 314 * s, y: 256 * s))

    ctx.saveGState()
    ctx.setShadow(offset: .zero, blur: 10 * s, color: emerald.withAlphaComponent(0.6).cgColor)
    ctx.addPath(pulsePath)
    ctx.setStrokeColor(emerald.withAlphaComponent(0.85).cgColor)
    ctx.setLineWidth(11 * s)
    ctx.setLineCap(.round)
    ctx.setLineJoin(.round)
    ctx.strokePath()
    ctx.restoreGState()

    // Luminous gradient stroke for the D silhouette
    ctx.saveGState()
    ctx.setShadow(offset: .zero, blur: 18 * s, color: cyan.withAlphaComponent(0.42).cgColor)
    ctx.addPath(dPath)
    ctx.setLineWidth(24 * s)
    ctx.setLineCap(.round)
    ctx.setLineJoin(.round)
    ctx.replacePathWithStrokedPath()
    ctx.clip()

    let dGradColors = [
        sky.cgColor,
        cyan.cgColor,
        emerald.cgColor,
        violet.cgColor
    ] as CFArray
    if let dGrad = CGGradient(colorsSpace: colorSpace, colors: dGradColors, locations: [0.0, 0.35, 0.68, 1.0]) {
        ctx.drawLinearGradient(
            dGrad,
            start: CGPoint(x: 160 * s, y: 140 * s),
            end: CGPoint(x: 345 * s, y: 372 * s),
            options: []
        )
    }
    ctx.restoreGState()

    // Three glowing port nodes along the outer arc of the D (FE / BE / App)
    func drawPortNode(cx: CGFloat, cy: CGFloat, r: CGFloat, color: NSColor) {
        ctx.saveGState()
        // Outer dark halo ring so the node seats cleanly on the D arc
        let halo = CGRect(x: (cx - r - 6) * s, y: (cy - r - 6) * s, width: (r + 6) * 2 * s, height: (r + 6) * 2 * s)
        ctx.setFillColor(NSColor(red: 0.055, green: 0.075, blue: 0.12, alpha: 1.0).cgColor)
        ctx.fillEllipse(in: halo)

        // Glowing colored node
        ctx.setShadow(offset: .zero, blur: 14 * s, color: color.withAlphaComponent(0.9).cgColor)
        let rect = CGRect(x: (cx - r) * s, y: (cy - r) * s, width: r * 2 * s, height: r * 2 * s)
        ctx.setFillColor(color.cgColor)
        ctx.fillEllipse(in: rect)

        // Inner specular highlight
        let spec = CGRect(x: (cx - r * 0.42) * s, y: (cy - r * 0.46) * s, width: r * 0.62 * s, height: r * 0.62 * s)
        ctx.setFillColor(NSColor.white.withAlphaComponent(0.48).cgColor)
        ctx.fillEllipse(in: spec)
        ctx.restoreGState()
    }

    // Points on the arc centered at (236, 256) with radius 108:
    // -48 deg (top-right), 0 deg (right), +48 deg (bottom-right)
    let rArc: CGFloat = 108
    let a1: CGFloat = -48 * .pi / 180
    let a2: CGFloat = 0
    let a3: CGFloat = 48 * .pi / 180

    drawPortNode(cx: 236 + rArc * cos(a1), cy: 256 + rArc * sin(a1), r: 19, color: sky)
    drawPortNode(cx: 236 + rArc * cos(a2), cy: 256 + rArc * sin(a2), r: 20, color: emerald)
    drawPortNode(cx: 236 + rArc * cos(a3), cy: 256 + rArc * sin(a3), r: 19, color: violet)

    ctx.restoreGState()

    // Crisp glass rim border around squircle
    let rimRect = cardRect.insetBy(dx: 1.2 * s, dy: 1.2 * s)
    let rimPath = CGPath(roundedRect: rimRect, cornerWidth: cornerRadius - 1.2 * s, cornerHeight: cornerRadius - 1.2 * s, transform: nil)
    ctx.saveGState()
    ctx.addPath(rimPath)
    ctx.setLineWidth(2.4 * s)
    ctx.replacePathWithStrokedPath()
    ctx.clip()
    let rimColors = [
        NSColor.white.withAlphaComponent(0.30).cgColor,
        NSColor.white.withAlphaComponent(0.11).cgColor,
        NSColor.white.withAlphaComponent(0.05).cgColor
    ] as CFArray
    if let rimGrad = CGGradient(colorsSpace: colorSpace, colors: rimColors, locations: [0.0, 0.45, 1.0]) {
        ctx.drawLinearGradient(
            rimGrad,
            start: CGPoint(x: 256 * s, y: 48 * s),
            end: CGPoint(x: 256 * s, y: 464 * s),
            options: []
        )
    }
    ctx.restoreGState()

    image.unlockFocus()
    return image
}

func savePNG(_ image: NSImage, pixels: Int, to url: URL) throws {
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: pixels,
        pixelsHigh: pixels,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    )!
    rep.size = NSSize(width: pixels, height: pixels)

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    image.draw(in: NSRect(x: 0, y: 0, width: pixels, height: pixels), from: .zero, operation: .copy, fraction: 1.0)
    NSGraphicsContext.restoreGraphicsState()

    guard let data = rep.representation(using: .png, properties: [:]) else {
        throw NSError(domain: "IconGen", code: 1)
    }
    try data.write(to: url)
}

let fm = FileManager.default
let outURL = URL(fileURLWithPath: outputDir)
let iconsetURL = outURL.appendingPathComponent("AppIcon.iconset")
try? fm.removeItem(at: iconsetURL)
try fm.createDirectory(at: iconsetURL, withIntermediateDirectories: true)

let master = drawDevportsIcon(size: 1024)
try savePNG(master, pixels: 512, to: outURL.appendingPathComponent("icon.png"))

let specs: [(name: String, px: Int)] = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024)
]

for spec in specs {
    let rendered = drawDevportsIcon(size: CGFloat(spec.px))
    try savePNG(rendered, pixels: spec.px, to: iconsetURL.appendingPathComponent(spec.name))
}

let icnsURL = outURL.appendingPathComponent("AppIcon.icns")
let proc = Process()
proc.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
proc.arguments = ["-c", "icns", iconsetURL.path, "-o", icnsURL.path]
try proc.run()
proc.waitUntilExit()

try? fm.removeItem(at: iconsetURL)

if proc.terminationStatus == 0 {
    print("Generated \(icnsURL.path) and \(outURL.appendingPathComponent("icon.png").path)")
} else {
    fputs("iconutil failed with status \(proc.terminationStatus)\n", stderr)
    exit(1)
}

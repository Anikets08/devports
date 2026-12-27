#!/usr/bin/env swift
import AppKit
import CoreGraphics
import Foundation

// Renders a crisp 1200x630 Open Graph social card for Devports
let args = CommandLine.arguments
let outPath = args.count > 1 ? args[1] : FileManager.default.currentDirectoryPath + "/site/og-image.jpg"
let iconPath = args.count > 2 ? args[2] : FileManager.default.currentDirectoryPath + "/assets/icon.png"

let width: CGFloat = 1200
let height: CGFloat = 630

let rep = NSBitmapImageRep(
    bitmapDataPlanes: nil,
    pixelsWide: Int(width),
    pixelsHigh: Int(height),
    bitsPerSample: 8,
    samplesPerPixel: 4,
    hasAlpha: true,
    isPlanar: false,
    colorSpaceName: .deviceRGB,
    bytesPerRow: 0,
    bitsPerPixel: 0
)!
rep.size = NSSize(width: width, height: height)

NSGraphicsContext.saveGraphicsState()
let rawCtx = NSGraphicsContext(bitmapImageRep: rep)!.cgContext
rawCtx.translateBy(x: 0, y: height)
rawCtx.scaleBy(x: 1, y: -1)
let nsCtx = NSGraphicsContext(cgContext: rawCtx, flipped: true)
NSGraphicsContext.current = nsCtx
let ctx = rawCtx

ctx.setAllowsAntialiasing(true)
ctx.setShouldAntialias(true)
ctx.interpolationQuality = .high

let cs = CGColorSpaceCreateDeviceRGB()

// Deep obsidian background
let bgColors = [
    NSColor(red: 0.055, green: 0.070, blue: 0.105, alpha: 1).cgColor,
    NSColor(red: 0.032, green: 0.042, blue: 0.068, alpha: 1).cgColor
] as CFArray
let bgGrad = CGGradient(colorsSpace: cs, colors: bgColors, locations: [0, 1])!
ctx.drawLinearGradient(bgGrad, start: CGPoint(x: 0, y: 0), end: CGPoint(x: width, y: height), options: [])

// Ambient cyan + emerald glow left
let glow1 = CGGradient(
    colorsSpace: cs,
    colors: [
        NSColor(red: 0.20, green: 0.88, blue: 0.96, alpha: 0.20).cgColor,
        NSColor(red: 0.24, green: 0.90, blue: 0.64, alpha: 0.06).cgColor,
        NSColor.clear.cgColor
    ] as CFArray,
    locations: [0, 0.5, 1]
)!
ctx.drawRadialGradient(glow1, startCenter: CGPoint(x: 240, y: 170), startRadius: 0, endCenter: CGPoint(x: 240, y: 170), endRadius: 420, options: [])

// Ambient violet glow right
let glow2 = CGGradient(
    colorsSpace: cs,
    colors: [
        NSColor(red: 0.74, green: 0.60, blue: 1.0, alpha: 0.16).cgColor,
        NSColor.clear.cgColor
    ] as CFArray,
    locations: [0, 1]
)!
ctx.drawRadialGradient(glow2, startCenter: CGPoint(x: 980, y: 460), startRadius: 0, endCenter: CGPoint(x: 980, y: 460), endRadius: 360, options: [])

// Subtle grid lines
ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.035).cgColor)
ctx.setLineWidth(1)
for x in stride(from: CGFloat(60), to: width, by: 60) {
    ctx.move(to: CGPoint(x: x, y: 0))
    ctx.addLine(to: CGPoint(x: x, y: height))
}
for y in stride(from: CGFloat(60), to: height, by: 60) {
    ctx.move(to: CGPoint(x: 0, y: y))
    ctx.addLine(to: CGPoint(x: width, y: y))
}
ctx.strokePath()

// Draw app icon on left
if let iconImg = NSImage(contentsOfFile: iconPath) {
    iconImg.draw(in: NSRect(x: 84, y: 112, width: 88, height: 88))
}

// Helper for drawing text in flipped coordinates
func drawText(_ string: String, at point: CGPoint, font: NSFont, color: NSColor, maxWidth: CGFloat = 620) {
    let attrs: [NSAttributedString.Key: Any] = [
        .font: font,
        .foregroundColor: color
    ]
    let attrStr = NSAttributedString(string: string, attributes: attrs)
    attrStr.draw(in: NSRect(x: point.x, y: point.y, width: maxWidth, height: 220))
}

// Brand title next to icon
drawText("Devports", at: CGPoint(x: 186, y: 126), font: .systemFont(ofSize: 34, weight: .bold), color: NSColor.white.withAlphaComponent(0.96))
drawText("For developers running AI agents", at: CGPoint(x: 188, y: 168), font: .systemFont(ofSize: 17, weight: .medium), color: NSColor(red: 0.20, green: 0.88, blue: 0.96, alpha: 0.95))

// Headline
drawText("Know which agent\nneeds you.", at: CGPoint(x: 92, y: 242), font: .systemFont(ofSize: 52, weight: .bold), color: NSColor.white.withAlphaComponent(0.97), maxWidth: 640)

// Subheadline
drawText("AI agents, ports, git worktrees, and disk space, all in your Mac’s menu bar.", at: CGPoint(x: 92, y: 398), font: .systemFont(ofSize: 22, weight: .regular), color: NSColor.white.withAlphaComponent(0.68), maxWidth: 590)

// Price pill
let pillRect = CGRect(x: 92, y: 492, width: 208, height: 50)
let pillPath = CGPath(roundedRect: pillRect, cornerWidth: 25, cornerHeight: 25, transform: nil)
ctx.addPath(pillPath)
ctx.setFillColor(NSColor(red: 0.24, green: 0.90, blue: 0.64, alpha: 0.16).cgColor)
ctx.fillPath()
ctx.addPath(pillPath)
ctx.setStrokeColor(NSColor(red: 0.24, green: 0.90, blue: 0.64, alpha: 0.5).cgColor)
ctx.setLineWidth(1.5)
ctx.strokePath()
drawText("Free · Open source", at: CGPoint(x: 116, y: 506), font: .systemFont(ofSize: 17, weight: .semibold), color: NSColor(red: 0.24, green: 0.90, blue: 0.64, alpha: 1.0))

// Right-side stylized popover card preview
let cardRect = CGRect(x: 745, y: 84, width: 375, height: 462)
let cardPath = CGPath(roundedRect: cardRect, cornerWidth: 20, cornerHeight: 20, transform: nil)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: 20), blur: 40, color: NSColor.black.withAlphaComponent(0.6).cgColor)
ctx.addPath(cardPath)
ctx.setFillColor(NSColor(red: 0.085, green: 0.105, blue: 0.145, alpha: 0.94).cgColor)
ctx.fillPath()
ctx.restoreGState()

ctx.addPath(cardPath)
ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.16).cgColor)
ctx.setLineWidth(1.2)
ctx.strokePath()

// Mini card header
ctx.setFillColor(NSColor(red: 0.24, green: 0.90, blue: 0.64, alpha: 1).cgColor)
ctx.fillEllipse(in: CGRect(x: 772, y: 112, width: 10, height: 10))
drawText("Devports", at: CGPoint(x: 790, y: 107), font: .systemFont(ofSize: 16, weight: .bold), color: .white)
let amber = NSColor(red: 1.0, green: 0.78, blue: 0.26, alpha: 1)
let emerald = NSColor(red: 0.24, green: 0.90, blue: 0.64, alpha: 1)
let quiet = NSColor.white.withAlphaComponent(0.45)
let dim = NSColor.white.withAlphaComponent(0.68)

// Agent summary
for (i, stat) in [("1", "needs you", amber), ("2", "working", emerald), ("1", "idle", dim)].enumerated() {
    let x = CGFloat([772, 890, 996][i])
    drawText(stat.0, at: CGPoint(x: x, y: 146), font: .systemFont(ofSize: 28, weight: .bold), color: stat.2)
    drawText(stat.1, at: CGPoint(x: x + 24, y: 158), font: .systemFont(ofSize: 14, weight: .medium), color: dim)
}

// Agents grouped by project
let groups: [(name: String, branch: String, agents: [(name: String, status: String, color: NSColor, age: String)])] = [
    ("orbit-checkout", "feat/stripe-v2", [
        ("Wire up Stripe webhooks", "Needs you: permission prompt", amber, "2m"),
        ("Fix flaky checkout tests", "Working", emerald, "6m")
    ]),
    ("orbit-mobile", "main", [
        ("Offline sync", "Working", emerald, "1m"),
        ("Upgrade Expo SDK", "Idle", quiet, "3d")
    ])
]
for (g, group) in groups.enumerated() {
    let top = CGFloat(204 + g * 164)
    let box = CGPath(roundedRect: CGRect(x: 772, y: top, width: 320, height: 152), cornerWidth: 12, cornerHeight: 12, transform: nil)
    ctx.addPath(box)
    ctx.setFillColor(NSColor.white.withAlphaComponent(0.05).cgColor)
    ctx.fillPath()
    ctx.addPath(box)
    ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.10).cgColor)
    ctx.setLineWidth(1)
    ctx.strokePath()
    drawText(group.name, at: CGPoint(x: 788, y: top + 12), font: .systemFont(ofSize: 15, weight: .bold), color: .white)
    let nameWidth = (group.name as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 15, weight: .bold)]).width
    drawText(group.branch, at: CGPoint(x: 798 + nameWidth, y: top + 15), font: .monospacedSystemFont(ofSize: 11.5, weight: .medium), color: quiet)
    for (a, agent) in group.agents.enumerated() {
        let y = top + 44 + CGFloat(a) * 52
        ctx.setFillColor(agent.color.cgColor)
        ctx.fillEllipse(in: CGRect(x: 789, y: y + 14, width: 9, height: 9))
        drawText(agent.name, at: CGPoint(x: 812, y: y), font: .systemFont(ofSize: 14.5, weight: .semibold), color: .white)
        drawText(agent.status, at: CGPoint(x: 812, y: y + 20), font: .systemFont(ofSize: 12, weight: .semibold), color: agent.color)
        drawText(agent.age, at: CGPoint(x: 1054, y: y + 8), font: .systemFont(ofSize: 13, weight: .medium), color: quiet)
    }
}

NSGraphicsContext.restoreGraphicsState()

let outURL = URL(fileURLWithPath: outPath)
try FileManager.default.createDirectory(at: outURL.deletingLastPathComponent(), withIntermediateDirectories: true)
let jpegData = rep.representation(using: .jpeg, properties: [.compressionFactor: 0.9])!
try jpegData.write(to: outURL)
print("Generated OG image: \(outURL.path)")

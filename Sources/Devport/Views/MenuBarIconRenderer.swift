import AppKit
import CoreGraphics
import Foundation

enum MenuBarDisplayMode: String, CaseIterable, Sendable {
    case compact   // D-pulse icon + stacked micro count / RAM
    case countOnly // D-pulse icon + port count
    case iconOnly  // D-pulse icon only

    var label: String {
        switch self {
        case .compact: return "Ports and memory"
        case .countOnly: return "Ports only"
        case .iconOnly: return "Icon only"
        }
    }
}

@MainActor
enum MenuBarIconRenderer {
    private struct CacheKey: Equatable {
        let portCount: Int
        let memText: String
        let waitingAgents: Int
        let mode: MenuBarDisplayMode
    }

    private static var lastKey: CacheKey?
    private static var lastImage: NSImage?

    static func render(
        portCount: Int,
        memText: String,
        waitingAgents: Int,
        mode: MenuBarDisplayMode
    ) -> NSImage {
        let key = CacheKey(portCount: portCount, memText: memText, waitingAgents: waitingAgents, mode: mode)
        if key == lastKey, let cached = lastImage {
            return cached
        }

        let height: CGFloat = 18
        let iconSize: CGFloat = 15
        let paddingX: CGFloat = 1

        let topFont = NSFont.monospacedDigitSystemFont(ofSize: 8.8, weight: .bold)
        let botFont = NSFont.monospacedDigitSystemFont(ofSize: 8.2, weight: .medium)
        let singleFont = NSFont.monospacedDigitSystemFont(ofSize: 11.5, weight: .semibold)

        let topAttrs: [NSAttributedString.Key: Any] = [
            .font: topFont,
            .foregroundColor: NSColor.black
        ]
        let botAttrs: [NSAttributedString.Key: Any] = [
            .font: botFont,
            .foregroundColor: NSColor.black.withAlphaComponent(0.76)
        ]
        let singleAttrs: [NSAttributedString.Key: Any] = [
            .font: singleFont,
            .foregroundColor: NSColor.black
        ]

        let countText = String(portCount)

        let totalWidth: CGFloat
        switch mode {
        case .iconOnly:
            totalWidth = iconSize + paddingX * 2
        case .countOnly:
            if portCount > 0 {
                let textW = ceil((countText as NSString).size(withAttributes: singleAttrs).width)
                totalWidth = paddingX + iconSize + 4 + textW + paddingX
            } else {
                totalWidth = iconSize + paddingX * 2
            }
        case .compact:
            if portCount > 0 {
                let topW = ceil((countText as NSString).size(withAttributes: topAttrs).width)
                let botW = !memText.isEmpty ? ceil((memText as NSString).size(withAttributes: botAttrs).width) : 0
                let textW = max(topW, botW)
                totalWidth = paddingX + iconSize + 4.5 + textW + paddingX
            } else {
                totalWidth = iconSize + paddingX * 2
            }
        }

        let badgeSize: CGFloat = 14
        let badgeWidth = waitingAgents > 0 ? badgeSize + 4 : 0
        let size = NSSize(width: totalWidth + badgeWidth, height: height)
        let image = NSImage(size: size, flipped: true) { _ in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            ctx.setAllowsAntialiasing(true)
            ctx.setShouldAntialias(true)

            // Draw crisp Devports D-pulse glyph on the left
            drawDevportsMark(
                in: ctx,
                rect: CGRect(x: paddingX, y: (height - iconSize) / 2.0, width: iconSize, height: iconSize)
            )

            let textX = paddingX + iconSize + 4.5

            switch mode {
            case .iconOnly:
                break

            case .countOnly:
                if portCount > 0 {
                    let textSize = (countText as NSString).size(withAttributes: singleAttrs)
                    let y = (height - textSize.height) / 2.0
                    (countText as NSString).draw(at: NSPoint(x: textX - 0.5, y: y), withAttributes: singleAttrs)
                }

            case .compact:
                if portCount > 0 {
                    if !memText.isEmpty {
                        // Sleek 2-line stacked micro-metric (iStat Menus style)
                        (countText as NSString).draw(at: NSPoint(x: textX, y: -0.5), withAttributes: topAttrs)
                        (memText as NSString).draw(at: NSPoint(x: textX, y: 8.5), withAttributes: botAttrs)
                    } else {
                        let textSize = (countText as NSString).size(withAttributes: singleAttrs)
                        let y = (height - textSize.height) / 2.0
                        (countText as NSString).draw(at: NSPoint(x: textX - 0.5, y: y), withAttributes: singleAttrs)
                    }
                }
            }

            if waitingAgents > 0 {
                let rect = CGRect(x: totalWidth + 3, y: (height - badgeSize) / 2, width: badgeSize, height: badgeSize)
                drawWaitingBadge(waitingAgents, in: ctx, rect: rect)
            }

            return true
        }

        image.isTemplate = true
        lastKey = key
        lastImage = image
        return image
    }

    /// Solid dot with the count punched out, so it stays legible as a monochrome template image
    private static func drawWaitingBadge(_ count: Int, in ctx: CGContext, rect: CGRect) {
        ctx.setFillColor(NSColor.black.cgColor)
        ctx.fillEllipse(in: rect)
        let text = (count > 9 ? "9+" : String(count)) as NSString
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: count > 9 ? 7.5 : 10, weight: .bold),
            .foregroundColor: NSColor.black
        ]
        let size = text.size(withAttributes: attrs)
        ctx.saveGState()
        ctx.setBlendMode(.destinationOut)
        text.draw(at: NSPoint(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2), withAttributes: attrs)
        ctx.restoreGState()
    }

    private static func drawDevportsMark(in ctx: CGContext, rect: CGRect) {
        let s = rect.width / 16.0
        let ox = rect.origin.x
        let oy = rect.origin.y

        ctx.saveGState()
        ctx.setStrokeColor(NSColor.black.cgColor)
        ctx.setFillColor(NSColor.black.cgColor)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)

        // Geometric D outline
        let dPath = CGMutablePath()
        dPath.move(to: CGPoint(x: ox + 2.4 * s, y: oy + 2.2 * s))
        dPath.addLine(to: CGPoint(x: ox + 7.2 * s, y: oy + 2.2 * s))
        dPath.addArc(
            center: CGPoint(x: ox + 7.2 * s, y: oy + 8.0 * s),
            radius: 5.8 * s,
            startAngle: -.pi / 2,
            endAngle: .pi / 2,
            clockwise: false
        )
        dPath.addLine(to: CGPoint(x: ox + 2.4 * s, y: oy + 13.8 * s))
        dPath.closeSubpath()

        ctx.addPath(dPath)
        ctx.setLineWidth(1.55 * s)
        ctx.strokePath()

        // Inner pulse / heartbeat line
        let pulse = CGMutablePath()
        pulse.move(to: CGPoint(x: ox + 4.3 * s, y: oy + 8.4 * s))
        pulse.addLine(to: CGPoint(x: ox + 5.7 * s, y: oy + 8.4 * s))
        pulse.addLine(to: CGPoint(x: ox + 6.9 * s, y: oy + 5.7 * s))
        pulse.addLine(to: CGPoint(x: ox + 8.3 * s, y: oy + 10.2 * s))
        pulse.addLine(to: CGPoint(x: ox + 9.4 * s, y: oy + 8.0 * s))
        pulse.addLine(to: CGPoint(x: ox + 10.8 * s, y: oy + 8.0 * s))

        ctx.addPath(pulse)
        ctx.setLineWidth(1.25 * s)
        ctx.strokePath()

        // Tiny port node dot on the right crest of the D
        let dotR: CGFloat = 1.45 * s
        ctx.fillEllipse(in: CGRect(
            x: ox + 13.0 * s - dotR,
            y: oy + 8.0 * s - dotR,
            width: dotR * 2,
            height: dotR * 2
        ))

        ctx.restoreGState()
    }
}

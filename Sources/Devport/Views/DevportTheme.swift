import AppKit
import SwiftUI

struct GlassBackdrop: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .hudWindow
    var blendingMode: NSVisualEffectView.BlendingMode = .behindWindow

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = blendingMode
        view.state = .followsWindowActiveState
        view.isEmphasized = true
        view.appearance = NSAppearance(named: .darkAqua)
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = material
        nsView.blendingMode = blendingMode
    }
}

enum DevportTheme {
    // Smoked translucent glass palette: lets wallpaper blur through while keeping high contrast
    static let smokeVeil = Color(red: 0.08, green: 0.095, blue: 0.13).opacity(0.38)
    static let topSpecularGlow = Color(red: 0.45, green: 0.72, blue: 1.0).opacity(0.09)

    static let cardFill = Color(red: 0.07, green: 0.085, blue: 0.115).opacity(0.34)
    static let cardHighlight = Color.white.opacity(0.055)
    static let cardElevated = Color.white.opacity(0.11)
    static let cardHover = Color.white.opacity(0.09)
    static let controlWell = Color.black.opacity(0.22)

    static let border = Color.white.opacity(0.12)
    static let borderStrong = Color.white.opacity(0.20)

    static var glassBorderGradient: LinearGradient {
        LinearGradient(
            colors: [
                Color.white.opacity(0.20),
                Color.white.opacity(0.08),
                Color.white.opacity(0.05)
            ],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    static let textPrimary = Color.white.opacity(0.96)
    static let textSecondary = Color.white.opacity(0.68)
    static let textMuted = Color.white.opacity(0.46)

    // Luminous jewel accents tuned to pop cleanly over frosted dark glass
    static let emerald = Color(red: 0.24, green: 0.90, blue: 0.64)   // #3DE6A3
    static let sky = Color(red: 0.30, green: 0.80, blue: 1.00)       // #4DCCFF
    static let cyan = Color(red: 0.20, green: 0.88, blue: 0.96)      // #33E0F5
    static let violet = Color(red: 0.74, green: 0.60, blue: 1.00)    // #BD99FF
    static let amber = Color(red: 1.00, green: 0.78, blue: 0.26)     // #FFC742
    static let rose = Color(red: 1.00, green: 0.45, blue: 0.50)      // #FF7380
    static let slate = Color(red: 0.70, green: 0.76, blue: 0.86)

    /// A color per project. Based on the name so it stays put, moving to the next free color on a
    /// clash so neighbours stay distinguishable until the palette runs out.
    static func projectTints(_ names: [String]) -> [String: Color] {
        let palette = [
            sky, violet, emerald, amber, rose, cyan,
            Color(red: 1.00, green: 0.60, blue: 0.35),
            Color(red: 0.98, green: 0.58, blue: 0.86)
        ]
        var used: Set<Int> = []
        var tints: [String: Color] = [:]
        for name in Set(names).sorted() {
            let hash = name.lowercased().utf8.reduce(UInt32(5381)) { ($0 &* 33) ^ UInt32($1) }
            var index = Int(hash % UInt32(palette.count))
            if used.count == palette.count { used = [] }
            while used.contains(index) { index = (index + 1) % palette.count }
            used.insert(index)
            tints[name] = palette[index]
        }
        return tints
    }
}

struct GlassCardModifier: ViewModifier {
    var cornerRadius: CGFloat = 12
    var opacity: Double = 1.0

    func body(content: Content) -> some View {
        content
            .background(
                ZStack {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .fill(DevportTheme.cardFill.opacity(opacity))
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [DevportTheme.cardHighlight.opacity(opacity), Color.clear],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                }
            )
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(DevportTheme.glassBorderGradient, lineWidth: 0.8)
            )
    }
}

extension View {
    func glassCard(cornerRadius: CGFloat = 12, opacity: Double = 1.0) -> some View {
        modifier(GlassCardModifier(cornerRadius: cornerRadius, opacity: opacity))
    }
}

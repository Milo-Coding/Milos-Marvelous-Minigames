import SwiftUI

/// One mark per color index, shared by every game that sorts by color, so that
/// nothing relies on hue alone. Shown in Colorblind Mode only.
enum ColorMark {
    /// Colorblind Mode's key, for `@AppStorage`.
    static let settingKey = "colorblind.on"
    /// Off, unless the phone itself is set to Differentiate Without Color.
    @MainActor static var isOnByDefault: Bool { UIAccessibility.shouldDifferentiateWithoutColor }

    static let symbols = ["heart.fill", "drop.fill", "leaf.fill", "star.fill", "moon.fill", "pawprint.fill",
                          "bolt.fill", "suit.diamond.fill", "cloud.fill", "flame.fill", "crown.fill", "circle.fill"]
    static func symbol(_ color: Int) -> String { symbols[color % symbols.count] }

    /// Draws a color's mark in a Canvas.
    static func draw(_ color: Int, in ctx: GraphicsContext, at p: CGPoint, size: CGFloat, paint: Color) {
        ctx.draw(Text(Image(systemName: symbol(color))).font(.system(size: size, weight: .bold)).foregroundStyle(paint), at: p)
    }
}

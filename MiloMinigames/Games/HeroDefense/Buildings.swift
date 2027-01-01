import SwiftUI

/// What stands on the Plots of Bow Rider and Ice Survive. Drawn in field
/// units around the middle of its feet, y growing downward.
struct Buildings {
    let ctx: GraphicsContext
    let time: Double
    let tint: Color
    let isIce: Bool

    private let wood = Color(red: 0.6, green: 0.42, blue: 0.25)
    private let dark = Color(red: 0.3, green: 0.19, blue: 0.1)
    private let steel = Color(red: 0.7, green: 0.73, blue: 0.78)

    /// `isBusy` turns its wheels and lights its windows.
    func paint(_ pad: HeroDefenseEngine.Pad, isBusy: Bool) {
        let level = pad.level, kick = max(0, 1 - pad.sinceShot / 0.35)
        ctx.groundShadow(CGRect(x: -6, y: -1.4, width: 13, height: 3.6), opacity: 0.35)
        switch pad.upgrade {
        case .catapult:
            box(-4.5, -2.6, 9, 1.6, wood)
            for x in [-3.2, 3.2] { wheel(x, -1, 1.5) }
            line(-2.5, -2.5, 0, -6, dark, 0.8); line(2.5, -2.5, 0, -6, dark, 0.8)
            // The arm snaps up as it throws.
            let a = -2.6 + kick * 1.5
            line(0, -5.2, cos(a) * 6, -5.2 + sin(a) * 6, wood.darker(0.15), 0.9)
            dot(cos(a) * 6, -5.2 + sin(a) * 6, 1.1, pad.cooldown < 1 ? Color(white: 0.5) : dark)
        case .ballista:
            box(-1.2, -4, 2.4, 4, wood)
            box(-3.5, -1.2, 7, 1.2, wood.darker(0.1))
            line(-4.5, -4.2, 4.5, -7, wood.darker(0.15), 1.1)
            let pull = pad.cooldown < 0.5 ? 1.0 : 0
            stroke([(1.2, -10.2), (3.4, -6.6), (4.4, -2.8)], dark, 0.8)
            stroke([(1.2, -10.2), (2.6 - pull * 3.5, -6.4 + pull * 1.1), (4.4, -2.8)], .white.opacity(0.8), 0.2)
            line(-2.5 + kick, -4.8, 6 + kick, -7.5, steel, 0.5)
        case .frost:
            poly([(-3, 0), (-2, -3), (2, -3), (3, 0)], Color(white: 0.55))
            let glow = 0.6 + 0.2 * sin(time * 3)
            ctx.fill(Path(ellipseIn: CGRect(x: -6, y: -13, width: 12, height: 12)), with: .radialGradient(Gradient(colors: [.cyan.opacity(glow * 0.6), .clear]), center: CGPoint(x: 0, y: -7), startRadius: 0, endRadius: 6))
            poly([(0, -11.5), (2.2, -7.5), (1.2, -3), (-1.2, -3), (-2.2, -7.5)], Color(red: 0.5, green: 0.85, blue: 1))
            poly([(0, -11.5), (0.3, -7), (-1.2, -3), (-2.2, -7.5)], Color(red: 0.8, green: 0.95, blue: 1))
        case .mine:
            poly([(-7, 0), (-5.5, -5), (-2, -8), (2.5, -7.4), (5.5, -4.5), (7, 0)], Color(red: 0.55, green: 0.48, blue: 0.42))
            poly([(-7, 0), (-5.5, -5), (-2, -8), (-1, -4), (-3, 0)], Color(red: 0.66, green: 0.58, blue: 0.5))
            arch(0, 0, 2.6, 4.8, Color(red: 0.12, green: 0.09, blue: 0.08))
            box(-3.2, -4.8, 0.9, 4.8, wood); box(2.3, -4.8, 0.9, 4.8, wood); box(-3.6, -5.6, 7.2, 1.1, wood)
            for k in 0..<min(6, level + 1) { dot(3.6 + Double(k % 3) * 1.1, -0.5 - Double(k / 3) * 0.9, 0.7, Color(red: 1, green: 0.8, blue: 0.2)) }
            let t = (time * 0.35).truncatingRemainder(dividingBy: 2), x = t < 1 ? t : 2 - t
            box(-2 - x * 3, -1.9, 2.6, 1.5, steel.darker(0.3)); dot(-1.4 - x * 3, -0.3, 0.45, dark); dot(0 - x * 3, -0.3, 0.45, dark)
        case .camp:
            tent(x: -3.4, y: 0, size: 3.2, tint)
            woodTower(x: 2.6, y: 0, height: 7)
            archer(x: 2.6, y: -7.6, kick)
            if level >= 5 { archer(x: 0.6, y: 1, kick) }
        case .tower:
            woodTower(x: 0, y: 0, height: 8 + min(3, Double(level) * 0.4))
            if isBusy { archer(x: 0, y: -8.6 - min(3, Double(level) * 0.4), kick) }
        case .sawmill:
            house(-6, 7.5, 4.6, roof: Color(red: 0.45, green: 0.32, blue: 0.24), lit: isBusy)
            for (k, dy) in [0.0, 0.0, -1.2].enumerated() { log(x: 2.6 + [0, 2.4, 1.2][k], y: dy) }
            // The saw.
            var g = ctx
            g.translateBy(x: 3.8, y: -3.6)
            g.rotate(by: .radians(isBusy ? time * 9 : 0))
            g.fill(starPath(center: .zero, outer: 2, inner: 1.55, points: 12), with: .color(steel))
            g.fill(Path(ellipseIn: CGRect(x: -0.45, y: -0.45, width: 0.9, height: 0.9)), with: .color(dark))
        case .hut:
            house(-5.5, 8, 4.4, roof: Color(red: 0.62, green: 0.32, blue: 0.24), lit: isBusy)
            line(3.2, 0, 3.2, -4.4, dark, 0.5); line(6.6, 0, 6.6, -4.4, dark, 0.5); line(3, -4.2, 6.8, -4.2, dark, 0.4)
            for k in 0..<3 { dot(3.9 + Double(k) * 1.05, -3.2 + sin(time * 2 + Double(k)) * 0.15, 0.55, Color(red: 0.8, green: 0.3, blue: 0.24)) }
        case .shelter:
            if level >= 3 { house(-1, 6.5, 6, roof: tint.darker(0.2), lit: true) }
            house(-6, 7, 4.4, roof: tint, lit: true)
            if level >= 5 { house(2.2, 4.5, 3.4, roof: tint.lighter(0.15), lit: true) }
        default: break
        }
    }

    // MARK: - Parts

    func box(_ x: Double, _ y: Double, _ w: Double, _ h: Double, _ c: Color) {
        let r = CGRect(x: x, y: y, width: w, height: h)
        ctx.sheen(Path(roundedRect: r, cornerRadius: 0.25), in: r, c, outline: c.darker(0.55), lineWidth: 0.25)
    }
    func line(_ x1: Double, _ y1: Double, _ x2: Double, _ y2: Double, _ c: Color, _ width: Double) { stroke([(x1, y1), (x2, y2)], c, width) }
    func stroke(_ points: [(Double, Double)], _ c: Color, _ width: Double) {
        var p = Path()
        p.addLines(points.map { CGPoint(x: $0.0, y: $0.1) })
        ctx.stroke(p, with: .color(c), style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
    }
    func poly(_ points: [(Double, Double)], _ c: Color) {
        var p = Path()
        p.addLines(points.map { CGPoint(x: $0.0, y: $0.1) })
        p.closeSubpath()
        ctx.fill(p, with: .color(c))
        ctx.stroke(p, with: .color(c.darker(0.5)), style: StrokeStyle(lineWidth: 0.25, lineJoin: .round))
    }
    func dot(_ x: Double, _ y: Double, _ r: Double, _ c: Color) {
        let at = CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)
        ctx.shaded(Path(ellipseIn: at), in: at, c, outline: c.darker(0.5), lineWidth: 0.2)
    }
    /// A doorway standing on (x, y).
    func arch(_ x: Double, _ y: Double, _ halfWidth: Double, _ height: Double, _ c: Color) {
        ctx.fill(Path(roundedRect: CGRect(x: x - halfWidth, y: y - height, width: halfWidth * 2, height: height), cornerRadii: .init(topLeading: halfWidth, topTrailing: halfWidth)), with: .color(c))
    }
    private func wheel(_ x: Double, _ y: Double, _ r: Double) {
        dot(x, y, r, wood.darker(0.2)); dot(x, y, r * 0.4, steel.darker(0.2))
    }
    private func log(x: Double, y: Double) {
        box(x - 1.1, y - 1.3, 2.4, 1.3, wood.darker(0.1))
        dot(x - 0.9, y - 0.65, 0.6, Color(red: 0.87, green: 0.72, blue: 0.5))
    }

    func tent(x: Double, y: Double, size: Double, _ c: Color) {
        poly([(x - size, y), (x, y - size * 1.5), (x + size, y)], c)
        poly([(x - size * 0.35, y), (x, y - size * 0.95), (x + size * 0.35, y)], c.darker(0.55))
        line(x, y - size * 1.5, x, y - size * 1.5 - 0.8, dark, 0.3)
    }

    /// A platform on crossed legs, with room for one on top.
    func woodTower(x: Double, y: Double, height h: Double) {
        line(x - 2.4, y, x - 1.6, y - h, wood.darker(0.2), 0.7); line(x + 2.4, y, x + 1.6, y - h, wood.darker(0.2), 0.7)
        line(x - 2.2, y - h * 0.15, x + 1.7, y - h * 0.75, dark, 0.4); line(x + 2.2, y - h * 0.15, x - 1.7, y - h * 0.75, dark, 0.4)
        box(x - 2.7, y - h - 1, 5.4, 1.3, wood)
        box(x - 2.7, y - h - 2.4, 0.6, 1.6, wood); box(x + 2.1, y - h - 2.4, 0.6, 1.6, wood)
    }

    private func archer(x: Double, y: Double, _ kick: Double) {
        Sprites.person(ctx, .init(body: tint, head: isIce ? .furHat(Color(red: 0.5, green: 0.36, blue: 0.24)) : .hood(tint.darker(0.3)), weapon: isIce ? .none : .bow),
                       feet: CGPoint(x: x, y: y), h: 4, pose: .init(attack: kick), shadow: false)
        if isIce { line(x + 0.8 + kick, y - 0.4, x + 1.8 + kick * 2, y - 5, wood, 0.35); dot(x + 1.8 + kick * 2, y - 5, 0.35, steel) }
    }

    /// A little log house whose left wall is at x.
    private func house(_ x: Double, _ width: Double, _ height: Double, roof: Color, lit: Bool) {
        box(x, -height, width, height, wood)
        for k in 1..<4 { line(x + 0.3, -height * Double(k) / 4, x + width - 0.3, -height * Double(k) / 4, dark.opacity(0.5), 0.18) }
        poly([(x - 0.9, -height + 0.2), (x + width * 0.3, -height - 3.2), (x + width * 0.7, -height - 3.2), (x + width + 0.9, -height + 0.2)], roof)
        if isIce { poly([(x + width * 0.08, -height - 1.6), (x + width * 0.3, -height - 3.4), (x + width * 0.7, -height - 3.4), (x + width * 0.92, -height - 1.6), (x + width * 0.6, -height - 2)], .white) }
        box(x + width * 0.15, -height * 0.65, 1.5, 1.5, lit ? Color(red: 1, green: 0.8, blue: 0.4) : Color(white: 0.3))
        arch(x + width * 0.68, 0, 0.9, height * 0.62, dark)
    }

    /// Flames over two crossed logs.
    func fire(x: Double, y: Double, size: Double) {
        line(x - size * 1.1, y, x + size * 1.1, y - size * 0.35, dark.lighter(0.1), size * 0.4)
        line(x + size * 1.1, y, x - size * 1.1, y - size * 0.35, dark.lighter(0.15), size * 0.4)
        for (k, c) in [Color.red, .orange, .yellow].enumerated() {
            let s = size * (1 - Double(k) * 0.28), lick = sin(time * (9 + Double(k) * 3)) * 0.25 * size
            var f = Path()
            f.move(to: CGPoint(x: x - s, y: y))
            f.addQuadCurve(to: CGPoint(x: x + lick, y: y - 2.7 * s), control: CGPoint(x: x - 1.1 * s, y: y - 1.5 * s))
            f.addQuadCurve(to: CGPoint(x: x + s, y: y), control: CGPoint(x: x + 1.1 * s, y: y - 1.5 * s))
            f.closeSubpath()
            ctx.fill(f, with: .color(c.opacity(0.95)))
        }
    }
}

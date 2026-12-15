import SwiftUI

/// Small standing figures drawn in code, shared by the action Minigames.
/// Each is seen from the side, a little from above, standing on `feet`.
enum Sprites {
    enum Head: Equatable {
        case bare, helmet(Color), hood(Color), horns(Color), furHat(Color), bandana(Color), crown, plume(Color)
    }

    enum Weapon: Equatable {
        case none, sword, club, bow, dagger, ax, staff(Color), bomb, spear
    }

    /// What a person looks like.
    struct Person {
        var body: Color
        var skin = Color(red: 0.96, green: 0.78, blue: 0.62)
        var legs = Color(red: 0.30, green: 0.24, blue: 0.22)
        var head: Head = .bare
        var weapon: Weapon = .none
        var shield: Color?
        var towerShield: Color?
        var cape: Color?
        var bulk = 1.0
        var eyes = Color(red: 0.12, green: 0.1, blue: 0.12)
        var beard: Color?
    }

    /// How a figure is posed this frame.
    struct Pose {
        /// +1 faces right, -1 faces left.
        var facing = 1.0
        /// Walk cycle in radians; legs only move while `moving`.
        var step = 0.0
        var moving = false
        /// 0 at rest, 1 at the peak of a strike.
        var attack = 0.0
        /// Hit flash, 0...1, washes the figure toward white.
        var flash = 0.0
        /// Frost, 0...1, washes it toward ice blue.
        var chill = 0.0

        func tone(_ c: Color) -> Color {
            var c = c
            if chill > 0 { c = c.mix(with: Color(red: 0.6, green: 0.85, blue: 1), by: 0.45 * chill) }
            if flash > 0 { c = c.mix(with: .white, by: 0.7 * flash) }
            return c
        }
    }

    private static let ink = Color(red: 0.13, green: 0.10, blue: 0.12)

    // MARK: - Person

    /// Draws `p` with its feet at `feet`, `h` points tall.
    static func person(_ ctx: GraphicsContext, _ p: Person, feet: CGPoint, h: CGFloat, pose: Pose, shadow: Bool = true) {
        if shadow {
            ctx.groundShadow(CGRect(x: feet.x - h * 0.3 * p.bulk, y: feet.y - h * 0.07, width: h * 0.6 * p.bulk, height: h * 0.16))
        }
        var g = ctx
        g.translateBy(x: feet.x, y: feet.y)
        g.scaleBy(x: h * pose.facing, y: h)
        let t = pose.tone
        let line = 0.035
        let outline = GraphicsContext.Shading.color(t(ink).opacity(0.85))
        let bob = pose.moving ? -abs(sin(pose.step)) * 0.05 : sin(pose.step * 0.5) * 0.012
        let w = 0.22 * p.bulk

        // Cape behind everything.
        if let cape = p.cape {
            var c = Path()
            c.move(to: CGPoint(x: -w * 0.6, y: -0.68 + bob))
            c.addQuadCurve(to: CGPoint(x: -w - 0.14 - sin(pose.step) * 0.03, y: -0.08),
                           control: CGPoint(x: -w - 0.12, y: -0.45))
            c.addLine(to: CGPoint(x: w * 0.3, y: -0.12))
            c.closeSubpath()
            g.fill(c, with: .color(t(cape.darker(0.15))))
            g.stroke(c, with: outline, lineWidth: line)
        }

        // Legs.
        for side in [-1.0, 1.0] {
            let swing = pose.moving ? sin(pose.step + (side > 0 ? 0 : .pi)) : 0
            let x = side * w * 0.42 + swing * 0.07
            let lift = pose.moving ? max(0, swing) * 0.05 : 0
            let leg = Path(roundedRect: CGRect(x: x - 0.065 * p.bulk, y: -0.32 + bob, width: 0.13 * p.bulk, height: 0.3 - lift),
                           cornerRadius: 0.05)
            g.fill(leg, with: .color(t(side > 0 ? p.legs : p.legs.darker(0.2))))
            g.stroke(leg, with: outline, lineWidth: line)
            let boot = Path(roundedRect: CGRect(x: x - 0.07 * p.bulk, y: -0.08 - lift, width: 0.17 * p.bulk, height: 0.08),
                            cornerRadius: 0.035)
            g.fill(boot, with: .color(t(p.legs.darker(0.45))))
        }

        // Body.
        let bodyRect = CGRect(x: -w, y: -0.7 + bob, width: w * 2, height: 0.42)
        let body = Path(roundedRect: bodyRect, cornerRadius: 0.13 * min(1.4, p.bulk))
        g.sheen(body, in: bodyRect, t(p.body), outline: t(ink).opacity(0.85), lineWidth: line)
        // Belt.
        g.fill(Path(CGRect(x: -w + 0.02, y: -0.4 + bob, width: w * 2 - 0.04, height: 0.05)), with: .color(t(p.body.darker(0.45))))
        g.fill(Path(roundedRect: CGRect(x: w * 0.3, y: -0.41 + bob, width: 0.07, height: 0.07), cornerRadius: 0.015),
               with: .color(t(Color(red: 0.95, green: 0.8, blue: 0.3))))

        // Back hand.
        let backHand = CGPoint(x: -w - 0.02, y: -0.45 + bob + (pose.moving ? sin(pose.step) * 0.04 : 0))
        g.fill(Path(ellipseIn: CGRect(x: backHand.x - 0.06, y: backHand.y - 0.06, width: 0.12, height: 0.12)), with: .color(t(p.skin)))

        // Head.
        let hc = CGPoint(x: 0.02, y: -0.86 + bob)
        let hr = 0.2
        let headRect = CGRect(x: hc.x - hr, y: hc.y - hr, width: hr * 2, height: hr * 2)
        if let beard = p.beard {
            var b = Path()
            b.move(to: CGPoint(x: hc.x - 0.1, y: hc.y + 0.05))
            b.addQuadCurve(to: CGPoint(x: hc.x + 0.2, y: hc.y + 0.05), control: CGPoint(x: hc.x + 0.08, y: hc.y + 0.36))
            g.fill(b, with: .color(t(beard)))
        }
        if case .hood(let c) = p.head {
            // The back of the hood frames the face.
            let back = CGRect(x: hc.x - hr - 0.07, y: hc.y - hr - 0.05, width: hr * 2 + 0.1, height: hr * 2 + 0.12)
            g.sheen(Path(ellipseIn: back), in: back, t(c.darker(0.15)), outline: t(ink).opacity(0.85), lineWidth: line)
        }
        g.shaded(Path(ellipseIn: headRect), in: headRect, t(p.skin), outline: t(ink).opacity(0.85), lineWidth: line)
        if let beard = p.beard {
            var b = Path()
            b.move(to: CGPoint(x: hc.x - 0.04, y: hc.y + 0.06))
            b.addQuadCurve(to: CGPoint(x: hc.x + 0.2, y: hc.y + 0.02), control: CGPoint(x: hc.x + 0.1, y: hc.y + 0.3))
            g.fill(b, with: .color(t(beard)))
        }
        // Eyes look the way it faces.
        for ex in [0.06, 0.15] {
            g.fill(Path(ellipseIn: CGRect(x: hc.x + ex - 0.028, y: hc.y - 0.04, width: 0.056, height: 0.07)), with: .color(t(p.eyes)))
        }
        drawHead(g, p.head, hc, hr, t, outline, line)

        // Shields and weapon in the front hand.
        let frontHand = CGPoint(x: w + 0.04, y: -0.47 + bob - (pose.moving ? sin(pose.step) * 0.04 : 0))
        drawWeapon(g, p.weapon, hand: frontHand, attack: pose.attack, t, outline, line)
        g.fill(Path(ellipseIn: CGRect(x: frontHand.x - 0.065, y: frontHand.y - 0.065, width: 0.13, height: 0.13)), with: .color(t(p.skin)))
        g.stroke(Path(ellipseIn: CGRect(x: frontHand.x - 0.065, y: frontHand.y - 0.065, width: 0.13, height: 0.13)), with: outline, lineWidth: line * 0.7)

        if let s = p.shield {
            let r = CGRect(x: w * 0.25, y: -0.62 + bob, width: 0.3, height: 0.3)
            g.shaded(Path(ellipseIn: r), in: r, t(s), outline: t(ink).opacity(0.85), lineWidth: line)
            g.fill(Path(ellipseIn: r.insetBy(dx: 0.1, dy: 0.1)), with: .color(t(Color(white: 0.85))))
        }
        if let s = p.towerShield {
            let r = CGRect(x: w * 0.35, y: -0.78 + bob, width: 0.26, height: 0.62)
            let shield = Path(roundedRect: r, cornerRadius: 0.07)
            g.sheen(shield, in: r, t(s), outline: t(ink).opacity(0.85), lineWidth: line)
            g.stroke(Path(roundedRect: r.insetBy(dx: 0.035, dy: 0.035), cornerRadius: 0.05),
                     with: .color(t(Color(red: 0.95, green: 0.82, blue: 0.4))), lineWidth: 0.025)
            // A simple emblem: a chevron.
            var chev = Path()
            chev.move(to: CGPoint(x: r.minX + 0.06, y: r.midY - 0.03))
            chev.addLine(to: CGPoint(x: r.midX, y: r.midY + 0.06))
            chev.addLine(to: CGPoint(x: r.maxX - 0.06, y: r.midY - 0.03))
            g.stroke(chev, with: .color(t(.white).opacity(0.85)), style: StrokeStyle(lineWidth: 0.04, lineCap: .round, lineJoin: .round))
        }
    }

    private static func drawHead(_ g: GraphicsContext, _ head: Head, _ hc: CGPoint, _ hr: Double,
                                 _ t: (Color) -> Color, _ outline: GraphicsContext.Shading, _ line: Double) {
        switch head {
        case .bare:
            var hair = Path()
            hair.addArc(center: hc, radius: hr, startAngle: .degrees(180), endAngle: .degrees(330), clockwise: false)
            hair.closeSubpath()
            g.fill(hair, with: .color(t(Color(red: 0.35, green: 0.22, blue: 0.14))))
        case .helmet(let c):
            var cap = Path()
            cap.addArc(center: CGPoint(x: hc.x, y: hc.y - 0.07), radius: hr + 0.025, startAngle: .degrees(180), endAngle: .degrees(0), clockwise: false)
            cap.closeSubpath()
            let r = CGRect(x: hc.x - hr, y: hc.y - hr, width: hr * 2, height: hr)
            g.sheen(cap, in: r, t(c), outline: nil)
            g.stroke(cap, with: outline, lineWidth: line)
            g.fill(Path(roundedRect: CGRect(x: hc.x - hr - 0.03, y: hc.y - 0.1, width: hr * 2 + 0.06, height: 0.055), cornerRadius: 0.03),
                   with: .color(t(c.darker(0.3))))
        case .plume(let c):
            drawHead(g, .helmet(Color(white: 0.72)), hc, hr, t, outline, line)
            var plume = Path()
            plume.move(to: CGPoint(x: hc.x, y: hc.y - hr))
            plume.addQuadCurve(to: CGPoint(x: hc.x - 0.24, y: hc.y - hr + 0.04), control: CGPoint(x: hc.x - 0.08, y: hc.y - hr - 0.2))
            plume.addQuadCurve(to: CGPoint(x: hc.x, y: hc.y - hr), control: CGPoint(x: hc.x - 0.1, y: hc.y - hr - 0.04))
            g.fill(plume, with: .color(t(c)))
        case .hood(let c):
            var hood = Path()
            hood.addArc(center: CGPoint(x: hc.x - 0.02, y: hc.y + 0.02), radius: hr + 0.04, startAngle: .degrees(160), endAngle: .degrees(345), clockwise: false)
            hood.addQuadCurve(to: CGPoint(x: hc.x - hr - 0.02, y: hc.y - 0.02), control: CGPoint(x: hc.x + 0.02, y: hc.y - 0.16))
            hood.closeSubpath()
            g.sheen(hood, in: CGRect(x: hc.x - hr, y: hc.y - hr, width: hr * 2, height: hr), t(c), outline: t(ink).opacity(0.85), lineWidth: line)
        case .horns(let c):
            for side in [-1.0, 1.0] {
                var horn = Path()
                horn.move(to: CGPoint(x: hc.x + side * 0.12, y: hc.y - 0.12))
                horn.addQuadCurve(to: CGPoint(x: hc.x + side * 0.3, y: hc.y - 0.34), control: CGPoint(x: hc.x + side * 0.3, y: hc.y - 0.12))
                horn.addLine(to: CGPoint(x: hc.x + side * 0.06, y: hc.y - 0.17))
                horn.closeSubpath()
                g.fill(horn, with: .color(t(Color(red: 0.95, green: 0.9, blue: 0.78))))
                g.stroke(horn, with: outline, lineWidth: line * 0.7)
            }
            drawHead(g, .helmet(c), hc, hr, t, outline, line)
        case .furHat(let c):
            let r = CGRect(x: hc.x - hr - 0.03, y: hc.y - hr - 0.08, width: hr * 2 + 0.06, height: hr + 0.06)
            let hat = Path(roundedRect: r, cornerRadius: 0.1)
            g.sheen(hat, in: r, t(c), outline: t(ink).opacity(0.85), lineWidth: line)
            g.fill(Path(roundedRect: CGRect(x: r.minX - 0.02, y: r.maxY - 0.07, width: r.width + 0.04, height: 0.09), cornerRadius: 0.045),
                   with: .color(t(Color(red: 0.93, green: 0.9, blue: 0.84))))
        case .bandana(let c):
            g.fill(Path(roundedRect: CGRect(x: hc.x - hr, y: hc.y - 0.13, width: hr * 2, height: 0.08), cornerRadius: 0.03), with: .color(t(c)))
            var tail = Path()
            tail.move(to: CGPoint(x: hc.x - hr, y: hc.y - 0.11))
            tail.addLine(to: CGPoint(x: hc.x - hr - 0.14, y: hc.y - 0.04))
            tail.addLine(to: CGPoint(x: hc.x - hr - 0.1, y: hc.y - 0.15))
            tail.closeSubpath()
            g.fill(tail, with: .color(t(c)))
        case .crown:
            crown(g, center: CGPoint(x: hc.x, y: hc.y - hr - 0.02), width: 0.34, t)
        }
    }

    /// A gold crown with three points, `width` wide, its band centered on `center`.
    static func crown(_ g: GraphicsContext, center c: CGPoint, width wd: Double, _ t: (Color) -> Color = { $0 }) {
        let h = wd * 0.6
        var p = Path()
        p.move(to: CGPoint(x: c.x - wd / 2, y: c.y + h * 0.25))
        p.addLine(to: CGPoint(x: c.x - wd / 2, y: c.y - h * 0.6))
        p.addLine(to: CGPoint(x: c.x - wd / 4, y: c.y - h * 0.15))
        p.addLine(to: CGPoint(x: c.x, y: c.y - h * 0.8))
        p.addLine(to: CGPoint(x: c.x + wd / 4, y: c.y - h * 0.15))
        p.addLine(to: CGPoint(x: c.x + wd / 2, y: c.y - h * 0.6))
        p.addLine(to: CGPoint(x: c.x + wd / 2, y: c.y + h * 0.25))
        p.closeSubpath()
        let gold = Color(red: 1, green: 0.8, blue: 0.2)
        g.sheen(p, in: CGRect(x: c.x - wd / 2, y: c.y - h * 0.8, width: wd, height: h * 1.05), t(gold),
                outline: t(Color(red: 0.55, green: 0.35, blue: 0.05)), lineWidth: wd * 0.06)
        g.fill(Path(ellipseIn: CGRect(x: c.x - wd * 0.07, y: c.y - h * 0.05, width: wd * 0.14, height: wd * 0.14)),
               with: .color(t(Color(red: 0.9, green: 0.15, blue: 0.25))))
    }

    private static func drawWeapon(_ g: GraphicsContext, _ weapon: Weapon, hand: CGPoint, attack: Double,
                                   _ t: (Color) -> Color, _ outline: GraphicsContext.Shading, _ line: Double) {
        var w = g
        w.translateBy(x: hand.x, y: hand.y)
        // Raised back at rest, swung forward and down on a strike.
        w.rotate(by: .radians(-0.5 + attack * 1.9))
        let wood = Color(red: 0.5, green: 0.32, blue: 0.17)
        let steel = Color(red: 0.82, green: 0.85, blue: 0.9)
        switch weapon {
        case .none:
            break
        case .sword, .dagger:
            let len = weapon == .sword ? 0.42 : 0.24
            let blade = Path(roundedRect: CGRect(x: -0.035, y: -len, width: 0.07, height: len), cornerRadius: 0.03)
            w.sheen(blade, in: CGRect(x: -0.035, y: -len, width: 0.07, height: len), t(steel), outline: t(ink).opacity(0.7), lineWidth: line * 0.7)
            w.fill(Path(roundedRect: CGRect(x: -0.09, y: -0.03, width: 0.18, height: 0.05), cornerRadius: 0.02),
                   with: .color(t(Color(red: 0.85, green: 0.65, blue: 0.2))))
        case .club:
            var club = Path()
            club.move(to: CGPoint(x: -0.03, y: 0.05))
            club.addLine(to: CGPoint(x: -0.07, y: -0.4))
            club.addQuadCurve(to: CGPoint(x: 0.07, y: -0.4), control: CGPoint(x: 0, y: -0.52))
            club.addLine(to: CGPoint(x: 0.03, y: 0.05))
            club.closeSubpath()
            w.sheen(club, in: CGRect(x: -0.07, y: -0.5, width: 0.14, height: 0.55), t(wood), outline: t(ink).opacity(0.8), lineWidth: line)
        case .ax:
            w.fill(Path(roundedRect: CGRect(x: -0.025, y: -0.45, width: 0.05, height: 0.5), cornerRadius: 0.02), with: .color(t(wood)))
            var head = Path()
            head.move(to: CGPoint(x: 0, y: -0.44))
            head.addQuadCurve(to: CGPoint(x: 0.2, y: -0.48), control: CGPoint(x: 0.12, y: -0.5))
            head.addQuadCurve(to: CGPoint(x: 0.2, y: -0.28), control: CGPoint(x: 0.25, y: -0.38))
            head.addQuadCurve(to: CGPoint(x: 0, y: -0.32), control: CGPoint(x: 0.12, y: -0.3))
            head.closeSubpath()
            w.sheen(head, in: CGRect(x: 0, y: -0.5, width: 0.22, height: 0.22), t(steel), outline: t(ink).opacity(0.8), lineWidth: line * 0.8)
        case .spear:
            w.fill(Path(roundedRect: CGRect(x: -0.02, y: -0.6, width: 0.04, height: 0.75), cornerRadius: 0.02), with: .color(t(wood)))
            var tip = Path()
            tip.move(to: CGPoint(x: 0, y: -0.75))
            tip.addLine(to: CGPoint(x: 0.05, y: -0.6))
            tip.addLine(to: CGPoint(x: -0.05, y: -0.6))
            tip.closeSubpath()
            w.fill(tip, with: .color(t(steel)))
        case .staff(let orb):
            w.fill(Path(roundedRect: CGRect(x: -0.025, y: -0.55, width: 0.05, height: 0.7), cornerRadius: 0.02), with: .color(t(wood)))
            let r = CGRect(x: -0.08, y: -0.68, width: 0.16, height: 0.16)
            w.fill(Path(ellipseIn: r.insetBy(dx: -0.06, dy: -0.06)),
                   with: .radialGradient(Gradient(colors: [orb.opacity(0.6), .clear]), center: CGPoint(x: r.midX, y: r.midY), startRadius: 0, endRadius: 0.15))
            w.shaded(Path(ellipseIn: r), in: r, t(orb), outline: nil)
        case .bow:
            var bow = Path()
            bow.move(to: CGPoint(x: 0.02, y: -0.3))
            bow.addQuadCurve(to: CGPoint(x: 0.02, y: 0.3), control: CGPoint(x: 0.26, y: 0))
            w.stroke(bow, with: .color(t(wood.darker(0.1))), style: StrokeStyle(lineWidth: 0.05, lineCap: .round))
            var string = Path()
            string.move(to: CGPoint(x: 0.02, y: -0.3))
            string.addLine(to: CGPoint(x: 0.02 - attack * 0.08, y: 0))
            string.addLine(to: CGPoint(x: 0.02, y: 0.3))
            w.stroke(string, with: .color(t(Color(white: 0.95))), lineWidth: 0.015)
        case .bomb:
            let r = CGRect(x: 0.0, y: -0.22, width: 0.22, height: 0.22)
            w.shaded(Path(ellipseIn: r), in: r, t(Color(white: 0.25)), outline: t(ink), lineWidth: line)
            var fuse = Path()
            fuse.move(to: CGPoint(x: 0.15, y: -0.21))
            fuse.addQuadCurve(to: CGPoint(x: 0.24, y: -0.3), control: CGPoint(x: 0.24, y: -0.22))
            w.stroke(fuse, with: .color(t(Color(red: 0.8, green: 0.7, blue: 0.5))), lineWidth: 0.025)
            w.fill(Path(ellipseIn: CGRect(x: 0.2, y: -0.34, width: 0.08, height: 0.08)), with: .color(.yellow))
            w.fill(Path(ellipseIn: CGRect(x: 0.215, y: -0.325, width: 0.05, height: 0.05)), with: .color(.white))
        }
    }

    // MARK: - Animals

    enum Beast { case wolf, hound, bear, horse }

    struct Animal {
        var kind: Beast
        var coat: Color
        var belly: Color?
        var collar: Color?
        var mane: Color?
    }

    /// Draws `a` side-on with its feet at `feet`, `len` points from nose to tail.
    static func animal(_ ctx: GraphicsContext, _ a: Animal, feet: CGPoint, len: CGFloat, pose: Pose, shadow: Bool = true) {
        if shadow {
            ctx.groundShadow(CGRect(x: feet.x - len * 0.5, y: feet.y - len * 0.08, width: len, height: len * 0.18))
        }
        var g = ctx
        g.translateBy(x: feet.x, y: feet.y)
        g.scaleBy(x: len * pose.facing, y: len)
        let t = pose.tone
        let line = 0.03
        let inkLine = t(ink).opacity(0.85)
        let bear = a.kind == .bear
        let horse = a.kind == .horse
        let legH = bear ? 0.2 : horse ? 0.36 : 0.26
        let bob = pose.moving ? -abs(sin(pose.step)) * 0.04 : sin(pose.step * 0.5) * 0.01
        let bodyTop = -legH - (bear ? 0.34 : horse ? 0.28 : 0.22) + bob
        let bodyRect = CGRect(x: -0.4, y: bodyTop, width: 0.78, height: -bodyTop - legH + 0.06)

        // Tail.
        var tail = Path()
        let wag = sin(pose.step * (pose.moving ? 1 : 0.6)) * 0.05
        tail.move(to: CGPoint(x: -0.36, y: bodyTop + 0.06))
        if horse {
            tail.addQuadCurve(to: CGPoint(x: -0.52, y: bodyTop + 0.35 + wag), control: CGPoint(x: -0.56, y: bodyTop))
            g.stroke(tail, with: .color(t(a.mane ?? a.coat.darker(0.4))), style: StrokeStyle(lineWidth: 0.07, lineCap: .round))
        } else if !bear {
            tail.addQuadCurve(to: CGPoint(x: -0.6, y: bodyTop - 0.05 + wag), control: CGPoint(x: -0.52, y: bodyTop + 0.12))
            g.stroke(tail, with: .color(t(a.coat.darker(0.1))), style: StrokeStyle(lineWidth: 0.08, lineCap: .round))
        }

        // Legs: far pair darker, then near pair.
        let legXs: [Double] = [-0.28, 0.24]
        for (pass, shade) in [(0, 0.3), (1, 0.0)] {
            for (k, lx) in legXs.enumerated() {
                let phase = pose.step + Double(k) * .pi + Double(pass) * .pi / 2
                let swing = pose.moving ? sin(phase) * 0.08 : 0
                let x = lx + swing + (pass == 0 ? 0.05 : 0)
                let leg = Path(roundedRect: CGRect(x: x - 0.045, y: -legH - 0.02 + bob, width: bear ? 0.12 : 0.09, height: legH + 0.02 - bob),
                               cornerRadius: 0.04)
                g.fill(leg, with: .color(t(a.coat.darker(0.15 + shade))))
                if horse {
                    g.fill(Path(roundedRect: CGRect(x: x - 0.05, y: -0.05, width: 0.1, height: 0.05), cornerRadius: 0.015),
                           with: .color(t(Color(white: 0.2))))
                }
            }
        }

        // Body.
        let body = Path(ellipseIn: bodyRect)
        g.shaded(body, in: bodyRect, t(a.coat), outline: inkLine, lineWidth: line)
        if let belly = a.belly {
            g.fill(Path(ellipseIn: CGRect(x: bodyRect.minX + 0.1, y: bodyRect.midY + 0.02, width: bodyRect.width - 0.2, height: bodyRect.height * 0.42)),
                   with: .color(t(belly).opacity(0.8)))
        }

        // Neck and head.
        let headC: CGPoint
        let headR: Double
        if horse {
            var neck = Path()
            neck.move(to: CGPoint(x: 0.2, y: bodyTop + 0.06))
            neck.addLine(to: CGPoint(x: 0.36, y: bodyTop - 0.22))
            neck.addLine(to: CGPoint(x: 0.48, y: bodyTop - 0.16))
            neck.addLine(to: CGPoint(x: 0.38, y: bodyTop + 0.14))
            neck.closeSubpath()
            g.fill(neck, with: .color(t(a.coat)))
            g.stroke(neck, with: .color(inkLine), lineWidth: line)
            headC = CGPoint(x: 0.47, y: bodyTop - 0.2)
            headR = 0.1
            let snout = CGRect(x: headC.x - 0.02, y: headC.y - 0.06, width: 0.2, height: 0.12)
            g.shaded(Path(roundedRect: snout, cornerRadius: 0.05), in: snout, t(a.coat), outline: inkLine, lineWidth: line)
            var mane = Path()
            mane.move(to: CGPoint(x: 0.36, y: bodyTop - 0.27))
            mane.addLine(to: CGPoint(x: 0.18, y: bodyTop + 0.06))
            g.stroke(mane, with: .color(t(a.mane ?? a.coat.darker(0.4))), style: StrokeStyle(lineWidth: 0.07, lineCap: .round))
        } else {
            headC = CGPoint(x: 0.4, y: bodyTop + (bear ? 0.06 : 0.0))
            headR = bear ? 0.15 : 0.13
            // Snout.
            let snout = CGRect(x: headC.x + headR * 0.4, y: headC.y - headR * 0.1, width: headR * (bear ? 1.0 : 1.3), height: headR * 0.8)
            g.shaded(Path(roundedRect: snout, cornerRadius: headR * 0.35), in: snout, t((a.belly ?? a.coat).mix(with: a.coat, by: 0.5)),
                     outline: inkLine, lineWidth: line)
            g.fill(Path(ellipseIn: CGRect(x: snout.maxX - 0.05, y: snout.minY - 0.005, width: 0.06, height: 0.05)), with: .color(t(ink)))
        }
        // Ears.
        for (dx, shade) in [(-0.06, 0.25), (0.03, 0.0)] {
            var ear = Path()
            if bear {
                let r = CGRect(x: headC.x + dx - 0.04, y: headC.y - headR - 0.04, width: 0.09, height: 0.09)
                ear = Path(ellipseIn: r)
            } else {
                ear.move(to: CGPoint(x: headC.x + dx - 0.04, y: headC.y - headR * 0.5))
                ear.addLine(to: CGPoint(x: headC.x + dx + 0.0, y: headC.y - headR - (horse ? 0.08 : 0.12)))
                ear.addLine(to: CGPoint(x: headC.x + dx + 0.06, y: headC.y - headR * 0.6))
                ear.closeSubpath()
            }
            g.fill(ear, with: .color(t(a.coat.darker(shade))))
            g.stroke(ear, with: .color(inkLine), lineWidth: line * 0.7)
        }
        if !horse {
            let hr = CGRect(x: headC.x - headR, y: headC.y - headR, width: headR * 2, height: headR * 2)
            g.shaded(Path(ellipseIn: hr), in: hr, t(a.coat), outline: inkLine, lineWidth: line)
        }
        // Eye.
        let eye = CGRect(x: headC.x + headR * 0.25, y: headC.y - headR * 0.35, width: 0.05, height: 0.055)
        g.fill(Path(ellipseIn: eye), with: .color(t(ink)))
        g.fill(Path(ellipseIn: CGRect(x: eye.minX + 0.012, y: eye.minY + 0.008, width: 0.018, height: 0.018)), with: .color(.white))
        if let collar = a.collar {
            g.stroke(Path(roundedRect: CGRect(x: headC.x - headR * 0.9, y: headC.y + headR * 0.6, width: headR * 1.0, height: 0.04), cornerRadius: 0.02),
                     with: .color(t(collar)), lineWidth: 0.045)
        }
    }
}

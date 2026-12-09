import SwiftUI

/// Draws one frame of a hero defense field through the Camera.
struct FieldPainter {
    typealias Engine = HeroDefenseEngine

    let ctx: GraphicsContext
    let camera: Camera
    let engine: Engine
    let tint: Color

    func paint() {
        paintGround()
        paintFrost()
        paintPads()
        paintBase()
        paintPickups()
        paintEnemies()
        paintProjectiles()
        paintHero()
    }

    static func padIcon(_ u: Engine.Upgrade) -> String {
        switch u {
        case .archers: "scope"
        case .catapult: "smallcircle.filled.circle"
        case .frost: "snowflake"
        case .walls: "shield.lefthalf.filled"
        case .hero: "figure.equestrian.sports"
        }
    }

    // MARK: - Ground

    /// Tufts of grass at fixed spots, so the ground shows movement.
    private static let tufts: [(Double, Double)] = {
        var g = SeededGenerator(seed: 42)
        return (0..<220).map { _ in
            (Double.random(in: 0..<Engine.width, using: &g), Double.random(in: 0..<Engine.height, using: &g))
        }
    }()

    private func paintGround() {
        let field = camera.rect(Engine.width / 2, Engine.height / 2, Engine.width / 2, Engine.height / 2)
        ctx.fill(Path(CGRect(x: -2000, y: -2000, width: 5000, height: 5000)), with: .color(Color(red: 0.22, green: 0.36, blue: 0.20)))
        ctx.fill(Path(field), with: .color(Color(red: 0.42, green: 0.66, blue: 0.33)))
        for (x, y) in Self.tufts {
            ctx.fill(Path(ellipseIn: camera.rect(x, y, 0.9, 0.6)), with: .color(Color(red: 0.33, green: 0.55, blue: 0.26)))
        }
        ctx.stroke(Path(field), with: .color(.black.opacity(0.25)), lineWidth: 2)
        // A dirt yard around the Base.
        ctx.fill(Path(ellipseIn: camera.rect(Engine.baseX, Engine.baseY, Engine.homeRadius)),
                 with: .color(Color(red: 0.70, green: 0.60, blue: 0.42).opacity(0.55)))
    }

    private func paintFrost() {
        let frost = engine.level(.frost)
        guard frost > 0 else { return }
        let r = 26 + 6 * Double(frost)
        let ring = Path(ellipseIn: camera.rect(Engine.baseX, Engine.baseY, r))
        ctx.fill(ring, with: .color(.cyan.opacity(0.10)))
        ctx.stroke(ring, with: .color(.cyan.opacity(0.45)), style: StrokeStyle(lineWidth: 1.5, dash: [5, 5]))
    }

    // MARK: - Pads

    private func paintPads() {
        for pad in engine.pads {
            let r = Engine.padRadius
            let circle = Path(ellipseIn: camera.rect(pad.x, pad.y, r))
            ctx.fill(circle, with: .color(.white.opacity(0.75)))
            ctx.stroke(circle, with: .color(tint.opacity(0.8)), lineWidth: 2)
            if let cost = engine.cost(pad.upgrade), pad.paid > 0 {
                var arc = Path()
                arc.addArc(center: camera.point(pad.x, pad.y), radius: camera.len(r),
                           startAngle: .degrees(-90), endAngle: .degrees(-90 + 360 * Double(pad.paid) / Double(cost)),
                           clockwise: false)
                ctx.stroke(arc, with: .color(.yellow), lineWidth: 4)
            }
            var icon = ctx.resolve(Image(systemName: Self.padIcon(pad.upgrade)))
            icon.shading = .color(tint)
            ctx.draw(icon, in: camera.rect(pad.x, pad.y - 0.8, 2.6))
            ctx.draw(Text(pad.level > 0 ? "Lv \(pad.level)" : "New")
                .font(.system(size: camera.len(1.9), weight: .bold))
                .foregroundStyle(.black.opacity(0.7)), at: camera.point(pad.x, pad.y + 2.8))
            let price: String = if let cost = engine.cost(pad.upgrade) { "\(cost - pad.paid) gold" } else { "MAX" }
            ctx.draw(Text(price)
                .font(.system(size: camera.len(2.2), weight: .heavy))
                .foregroundStyle(.white), at: camera.point(pad.x, pad.y - r - 2))
        }
    }

    // MARK: - Base

    private func paintBase() {
        let r = Engine.baseRadius
        let wall = Path(ellipseIn: camera.rect(Engine.baseX, Engine.baseY, r))
        ctx.fill(wall, with: .color(Color(red: 0.55, green: 0.55, blue: 0.58)))
        ctx.stroke(wall, with: .color(Color(red: 0.35, green: 0.35, blue: 0.38)), lineWidth: camera.len(1.2))
        // Battlements.
        for k in 0..<12 {
            let a = Double(k) / 12 * 2 * .pi
            ctx.fill(Path(camera.rect(Engine.baseX + cos(a) * r, Engine.baseY + sin(a) * r, 1)),
                     with: .color(Color(red: 0.42, green: 0.42, blue: 0.45)))
        }
        let tower = Path(ellipseIn: camera.rect(Engine.baseX, Engine.baseY, r * 0.5))
        ctx.fill(tower, with: .color(Color(red: 0.66, green: 0.50, blue: 0.36)))
        ctx.stroke(tower, with: .color(.black.opacity(0.3)), lineWidth: 1)
        // A flag.
        var pole = Path()
        pole.move(to: camera.point(Engine.baseX, Engine.baseY))
        pole.addLine(to: camera.point(Engine.baseX, Engine.baseY - 8))
        ctx.stroke(pole, with: .color(.black.opacity(0.6)), lineWidth: 1.5)
        var flag = Path()
        flag.move(to: camera.point(Engine.baseX, Engine.baseY - 8))
        flag.addLine(to: camera.point(Engine.baseX + 4.5, Engine.baseY - 6.8))
        flag.addLine(to: camera.point(Engine.baseX, Engine.baseY - 5.6))
        ctx.fill(flag, with: .color(tint))
        healthBar(Engine.baseX, Engine.baseY - r - 3, width: 16, engine.baseHP / engine.baseMaxHP, .orange)
    }

    private func healthBar(_ x: Double, _ y: Double, width: Double, _ fraction: Double, _ color: Color) {
        let back = camera.rect(x, y, width / 2, 0.7)
        ctx.fill(Path(roundedRect: back, cornerRadius: 2), with: .color(.black.opacity(0.45)))
        var front = back
        front.size.width *= max(0, min(1, fraction))
        ctx.fill(Path(roundedRect: front, cornerRadius: 2), with: .color(fraction < 0.3 ? .red : color))
    }

    // MARK: - Things on the field

    private func paintPickups() {
        for p in engine.pickups {
            let r = p.value >= 10 ? 1.7 : 1.2
            let coin = Path(ellipseIn: camera.rect(p.x, p.y, r))
            ctx.fill(coin, with: .color(Color(red: 1, green: 0.82, blue: 0.2)))
            ctx.stroke(coin, with: .color(Color(red: 0.7, green: 0.5, blue: 0.05)), lineWidth: 1)
        }
    }

    private func paintEnemies() {
        for e in engine.enemies {
            let r = e.kind.radius
            let color: Color = switch e.kind {
            case .raider: Color(red: 0.80, green: 0.25, blue: 0.22)
            case .runner: Color(red: 0.95, green: 0.55, blue: 0.20)
            case .brute: Color(red: 0.45, green: 0.18, blue: 0.20)
            case .warlord: Color(red: 0.35, green: 0.12, blue: 0.45)
            }
            let body = Path(ellipseIn: camera.rect(e.x, e.y, r))
            ctx.fill(body, with: .color(color))
            ctx.stroke(body, with: .color(e.chilled > 0 ? .cyan : .black.opacity(0.4)), lineWidth: e.chilled > 0 ? 2 : 1)
            // Eyes look toward the Base.
            let a = atan2(Engine.baseY - e.y, Engine.baseX - e.x)
            for side in [-0.5, 0.5] {
                let ex = e.x + cos(a + side) * r * 0.5, ey = e.y + sin(a + side) * r * 0.5
                ctx.fill(Path(ellipseIn: camera.rect(ex, ey, r * 0.2)), with: .color(.white))
            }
            if e.kind == .warlord {
                ctx.draw(Text("👑").font(.system(size: camera.len(4))), at: camera.point(e.x, e.y - r - 1.5))
            }
            if e.hp < e.maxHP {
                healthBar(e.x, e.y - r - 1.4, width: max(5, r * 2.2), e.hp / e.maxHP, .green)
            }
        }
    }

    private func paintProjectiles() {
        for p in engine.projectiles {
            switch p.kind {
            case .stone:
                ctx.fill(Path(ellipseIn: camera.rect(p.x, p.y, 1.3)), with: .color(Color(red: 0.4, green: 0.38, blue: 0.36)))
            case .arrow, .towerArrow:
                let a = atan2(p.ty - p.y, p.tx - p.x)
                var line = Path()
                line.move(to: camera.point(p.x - cos(a) * 2.4, p.y - sin(a) * 2.4))
                line.addLine(to: camera.point(p.x, p.y))
                ctx.stroke(line, with: .color(p.kind == .arrow ? Color(red: 0.35, green: 0.22, blue: 0.1) : .black.opacity(0.7)),
                           lineWidth: 1.6)
            }
        }
    }

    // MARK: - Hero

    private func paintHero() {
        guard engine.isHeroUp else { return }
        let x = engine.heroX, y = engine.heroY, a = engine.heroFacing
        switch engine.variant {
        case .bowRider: paintRider(x, y, facing: a)
        }
        healthBar(x, y - 6, width: 8, engine.heroHP / engine.heroMaxHP, .green)
    }

    /// A horse seen from above, with its rider and bow.
    private func paintRider(_ x: Double, _ y: Double, facing a: Double) {
        var horse = ctx
        horse.translateBy(x: camera.point(x, y).x, y: camera.point(x, y).y)
        horse.rotate(by: .radians(a))
        let u = camera.scale
        let brown = Color(red: 0.55, green: 0.36, blue: 0.20)
        horse.fill(Path(ellipseIn: CGRect(x: -3.6 * u, y: -1.5 * u, width: 7.2 * u, height: 3 * u)), with: .color(brown))
        horse.fill(Path(ellipseIn: CGRect(x: 2.6 * u, y: -0.9 * u, width: 2.6 * u, height: 1.8 * u)), with: .color(brown))
        horse.fill(Path(CGRect(x: -4.6 * u, y: -0.3 * u, width: 1.4 * u, height: 0.6 * u)), with: .color(.black.opacity(0.7)))
        // Rider.
        horse.fill(Path(ellipseIn: CGRect(x: -1.4 * u, y: -1.4 * u, width: 2.8 * u, height: 2.8 * u)), with: .color(tint))
        horse.stroke(Path(ellipseIn: CGRect(x: -1.4 * u, y: -1.4 * u, width: 2.8 * u, height: 2.8 * u)), with: .color(.white), lineWidth: 1)
        // Bow, held out to the left.
        var bow = Path()
        bow.addArc(center: CGPoint(x: 0.4 * u, y: -1.2 * u), radius: 2.2 * u, startAngle: .degrees(200), endAngle: .degrees(340), clockwise: false)
        horse.stroke(bow, with: .color(Color(red: 0.35, green: 0.22, blue: 0.1)), lineWidth: 1.6)
    }
}

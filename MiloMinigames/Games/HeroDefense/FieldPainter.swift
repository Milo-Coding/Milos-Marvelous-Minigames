import SwiftUI

/// Draws one frame of a hero defense field through the Camera.
struct FieldPainter {
    typealias Engine = HeroDefenseEngine

    let ctx: GraphicsContext
    let camera: Camera
    let engine: Engine
    let tint: Color

    private var isIce: Bool { engine.variant == .iceSurvive }

    func paint() {
        paintGround()
        paintFrost()
        paintTrees()
        paintPads()
        paintBase()
        paintPickups()
        paintEnemies()
        paintProjectiles()
        paintHero()
        paintNight()
    }

    static func padIcon(_ u: Engine.Upgrade) -> String {
        switch u {
        case .archers: "scope"
        case .catapult: "smallcircle.filled.circle"
        case .frost: "snowflake"
        case .walls: "shield.lefthalf.filled"
        case .hero: "figure.equestrian.sports"
        case .tower: "scope"
        case .base: "house.fill"
        case .repair: "hammer.fill"
        case .barricade: "square.split.bottomrightquarter.fill"
        case .post: "figure.fencing"
        }
    }

    static func resourceName(_ r: Engine.Resource) -> String {
        switch r {
        case .gold: "gold"
        case .wood: "wood"
        case .meat: "meat"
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
        let outside = isIce ? Color(red: 0.45, green: 0.55, blue: 0.62) : Color(red: 0.22, green: 0.36, blue: 0.20)
        let ground = isIce ? Color(red: 0.93, green: 0.96, blue: 0.99) : Color(red: 0.42, green: 0.66, blue: 0.33)
        let tuft = isIce ? Color(red: 0.80, green: 0.87, blue: 0.94) : Color(red: 0.33, green: 0.55, blue: 0.26)
        ctx.fill(Path(CGRect(x: -2000, y: -2000, width: 5000, height: 5000)), with: .color(outside))
        ctx.fill(Path(field), with: .color(ground))
        for (x, y) in Self.tufts {
            ctx.fill(Path(ellipseIn: camera.rect(x, y, 0.9, 0.6)), with: .color(tuft))
        }
        ctx.stroke(Path(field), with: .color(.black.opacity(0.25)), lineWidth: 2)
        // A trodden yard around the Base.
        let yard = isIce ? Color(red: 0.72, green: 0.74, blue: 0.78) : Color(red: 0.70, green: 0.60, blue: 0.42)
        ctx.fill(Path(ellipseIn: camera.rect(Engine.baseX, Engine.baseY, Engine.homeRadius)),
                 with: .color(yard.opacity(0.55)))
    }

    private func paintFrost() {
        let frost = engine.level(.frost)
        guard frost > 0 else { return }
        let r = engine.frostRadius()
        let ring = Path(ellipseIn: camera.rect(Engine.baseX, Engine.baseY, r))
        ctx.fill(ring, with: .color(.cyan.opacity(0.10)))
        ctx.stroke(ring, with: .color(.cyan.opacity(0.45)), style: StrokeStyle(lineWidth: 1.5, dash: [5, 5]))
    }

    // MARK: - Pads

    private func paintPads() {
        for pad in engine.pads {
            let locked = pad.unlockAt > engine.level(.base)
            if (pad.upgrade == .barricade || pad.upgrade == .post) && pad.level > 0 {
                paintBuilt(pad)
                continue
            }
            let r = Engine.padRadius
            let circle = Path(ellipseIn: camera.rect(pad.x, pad.y, r))
            // A Pad resting after a level-up is dimmed until it takes more.
            ctx.fill(circle, with: .color(.white.opacity(locked || pad.rest > 0 ? 0.35 : 0.75)))
            ctx.stroke(circle, with: .color(locked ? .gray : tint.opacity(0.8)),
                       style: StrokeStyle(lineWidth: 2, dash: locked ? [4, 3] : []))
            let price = engine.price(pad)
            if let price, pad.paid > 0 {
                var arc = Path()
                arc.addArc(center: camera.point(pad.x, pad.y), radius: camera.len(r),
                           startAngle: .degrees(-90), endAngle: .degrees(-90 + 360 * Double(pad.paid) / Double(price.amount)),
                           clockwise: false)
                ctx.stroke(arc, with: .color(.yellow), lineWidth: 4)
            }
            let symbol = isIce && pad.upgrade == .hero ? "figure.walk" : Self.padIcon(pad.upgrade)
            var icon = ctx.resolve(Image(systemName: locked ? "lock.fill" : symbol))
            icon.shading = .color(locked ? .gray : tint)
            ctx.draw(icon, in: camera.rect(pad.x, pad.y - 0.8, 2.6))
            let caption: String = if locked { "Base \(pad.unlockAt)" }
                else if pad.upgrade == .repair { "Repair" }
                else if pad.level > 0 { "Lv \(pad.level)" }
                else { pad.upgrade == .barricade || pad.upgrade == .post ? "Build" : "New" }
            ctx.draw(Text(caption)
                .font(.system(size: camera.len(1.9), weight: .bold))
                .foregroundStyle(.black.opacity(0.7)), at: camera.point(pad.x, pad.y + 2.8))
            guard !locked else { continue }
            priceTag(pad, price, at: pad.y - r - 2)
        }
    }

    private func priceTag(_ pad: Engine.Pad, _ price: Engine.Price?, at y: Double) {
        let text: String = if let price { "\(price.amount - pad.paid) \(Self.resourceName(price.resource))" } else { "MAX" }
        ctx.draw(Text(text)
            .font(.system(size: camera.len(2.2), weight: .heavy))
            .foregroundStyle(isIce ? Color(red: 0.2, green: 0.25, blue: 0.35) : .white), at: camera.point(pad.x, y))
    }

    /// A built Barricade (a short wall of stakes) or Spear Post, standing on
    /// its Build Spot so the Hero can still upgrade it there.
    private func paintBuilt(_ pad: Engine.Pad) {
        let wood = Color(red: 0.55, green: 0.36, blue: 0.20)
        let dark = Color(red: 0.36, green: 0.22, blue: 0.11)
        let a = atan2(pad.y - Engine.baseY, pad.x - Engine.baseX) + .pi / 2
        if pad.upgrade == .barricade {
            let broken = pad.hp <= 0
            for k in -3...3 {
                let x = pad.x + cos(a) * Double(k) * 1.6, y = pad.y + sin(a) * Double(k) * 1.6
                let stake = Path(ellipseIn: camera.rect(x, y, 1.1))
                ctx.fill(stake, with: .color(broken ? wood.opacity(0.35) : wood))
                ctx.stroke(stake, with: .color(dark.opacity(broken ? 0.3 : 1)), lineWidth: 1)
            }
            healthBar(pad.x, pad.y - 4, width: 9, pad.hp / engine.barricadeMaxHP(pad.level), .brown)
        } else {
            let base = Path(ellipseIn: camera.rect(pad.x, pad.y, 3.4))
            ctx.fill(base, with: .color(wood))
            ctx.stroke(base, with: .color(dark), lineWidth: 1.5)
            ctx.fill(Path(ellipseIn: camera.rect(pad.x, pad.y, 1.5)), with: .color(tint))
        }
        ctx.draw(Text("Lv \(pad.level)").font(.system(size: camera.len(1.8), weight: .bold))
            .foregroundStyle(dark), at: camera.point(pad.x, pad.y + 4.2))
        priceTag(pad, engine.price(pad), at: pad.y - 6.5)
    }

    // MARK: - Trees

    private func paintTrees() {
        for t in engine.trees {
            if t.wood == 0 {
                let stump = Path(ellipseIn: camera.rect(t.x, t.y, 1.6))
                ctx.fill(stump, with: .color(Color(red: 0.55, green: 0.38, blue: 0.22)))
                ctx.stroke(Path(ellipseIn: camera.rect(t.x, t.y, 0.8)), with: .color(Color(red: 0.4, green: 0.26, blue: 0.14)), lineWidth: 1)
                continue
            }
            let size = 2.6 + 0.35 * Double(t.wood)
            let pine = Color(red: 0.13, green: 0.36, blue: 0.24)
            for (dx, dy, r) in [(0.0, 0.6, 1.0), (-0.5, -0.2, 0.8), (0.5, -0.4, 0.75)] {
                ctx.fill(Path(ellipseIn: camera.rect(t.x + dx * size, t.y + dy * size * 0.6, size * r)), with: .color(pine))
            }
            // Snow on the branches.
            for (dx, dy) in [(-0.4, -0.5), (0.3, -0.7), (0.1, 0.1)] {
                ctx.fill(Path(ellipseIn: camera.rect(t.x + dx * size, t.y + dy * size, size * 0.28)), with: .color(.white.opacity(0.9)))
            }
        }
    }

    private func paintNight() {
        guard engine.isNight else { return }
        // Darkness everywhere but the firelight around the Base.
        var dark = Path(CGRect(x: -2000, y: -2000, width: 5000, height: 5000))
        dark.addEllipse(in: camera.rect(Engine.baseX, Engine.baseY, Engine.homeRadius + 14))
        ctx.fill(dark, with: .color(Color(red: 0.03, green: 0.05, blue: 0.18).opacity(0.42)), style: FillStyle(eoFill: true))
    }

    // MARK: - Base

    private func paintBase() {
        let r = Engine.baseRadius
        // Stone in Bow Rider, a log palisade in Ice Survive.
        let fill = isIce ? Color(red: 0.62, green: 0.44, blue: 0.27) : Color(red: 0.55, green: 0.55, blue: 0.58)
        let edge = isIce ? Color(red: 0.40, green: 0.26, blue: 0.14) : Color(red: 0.35, green: 0.35, blue: 0.38)
        let wall = Path(ellipseIn: camera.rect(Engine.baseX, Engine.baseY, r))
        ctx.fill(wall, with: .color(fill))
        ctx.stroke(wall, with: .color(edge), lineWidth: camera.len(1.2))
        // Battlements, or the tops of the logs.
        for k in 0..<(isIce ? 18 : 12) {
            let a = Double(k) / (isIce ? 18 : 12) * 2 * .pi
            let spot = camera.rect(Engine.baseX + cos(a) * r, Engine.baseY + sin(a) * r, isIce ? 1.1 : 1)
            ctx.fill(isIce ? Path(ellipseIn: spot) : Path(spot), with: .color(edge.opacity(0.85)))
        }
        if isIce {
            // The campfire's glow.
            ctx.fill(Path(ellipseIn: camera.rect(Engine.baseX, Engine.baseY + r * 0.15, r * 0.75)),
                     with: .radialGradient(Gradient(colors: [.orange.opacity(0.7), .clear]),
                                           center: camera.point(Engine.baseX, Engine.baseY + r * 0.15),
                                           startRadius: 0, endRadius: camera.len(r * 0.75)))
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
            if p.resource == .meat {
                paintMeat(p)
                continue
            }
            let r = p.value >= 10 ? 1.7 : 1.2
            let coin = Path(ellipseIn: camera.rect(p.x, p.y, r))
            ctx.fill(coin, with: .color(Color(red: 1, green: 0.82, blue: 0.2)))
            ctx.stroke(coin, with: .color(Color(red: 0.7, green: 0.5, blue: 0.05)), lineWidth: 1)
        }
    }

    /// A haunch of meat: a bone with a red lump on it.
    private func paintMeat(_ p: Engine.Pickup) {
        let r = p.value >= 5 ? 1.6 : 1.2
        var bone = Path()
        bone.move(to: camera.point(p.x, p.y))
        bone.addLine(to: camera.point(p.x + r * 1.3, p.y - r * 1.3))
        ctx.stroke(bone, with: .color(Color(red: 0.95, green: 0.92, blue: 0.85)), lineWidth: camera.len(0.6))
        let lump = Path(ellipseIn: camera.rect(p.x - r * 0.2, p.y + r * 0.2, r))
        ctx.fill(lump, with: .color(Color(red: 0.78, green: 0.25, blue: 0.22)))
        ctx.stroke(lump, with: .color(Color(red: 0.5, green: 0.12, blue: 0.1)), lineWidth: 1)
    }

    private func paintEnemies() {
        for e in engine.enemies {
            let r = e.kind.radius
            let color: Color = switch e.kind {
            case .raider: Color(red: 0.80, green: 0.25, blue: 0.22)
            case .runner: Color(red: 0.95, green: 0.55, blue: 0.20)
            case .brute: Color(red: 0.45, green: 0.18, blue: 0.20)
            case .warlord: Color(red: 0.35, green: 0.12, blue: 0.45)
            case .wolf: Color(red: 0.50, green: 0.52, blue: 0.56)
            case .bear: Color(red: 0.42, green: 0.28, blue: 0.18)
            case .greatBear: Color(red: 0.88, green: 0.90, blue: 0.94)
            }
            if isIce {
                // Ears, so they read as animals.
                let a = atan2(Engine.baseY - e.y, Engine.baseX - e.x)
                for side in [-0.9, 0.9] {
                    let ex = e.x + cos(a + side) * r * 0.85, ey = e.y + sin(a + side) * r * 0.85
                    ctx.fill(Path(ellipseIn: camera.rect(ex, ey, r * 0.35)), with: .color(color))
                }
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
            if e.kind == .warlord || e.kind == .greatBear {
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
            case .spear:
                let a = atan2(p.ty - p.y, p.tx - p.x)
                var line = Path()
                line.move(to: camera.point(p.x - cos(a) * 3.4, p.y - sin(a) * 3.4))
                line.addLine(to: camera.point(p.x, p.y))
                ctx.stroke(line, with: .color(Color(red: 0.45, green: 0.30, blue: 0.16)), lineWidth: 1.6)
                ctx.fill(Path(ellipseIn: camera.rect(p.x, p.y, 0.5)), with: .color(.gray))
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
        case .iceSurvive: paintWoodcutter(x, y, facing: a)
        }
        healthBar(x, y - 6, width: 8, engine.heroHP / engine.heroMaxHP, .green)
    }

    /// A woodcutter in a fur hat, ax in hand, with the Stack on its back.
    private func paintWoodcutter(_ x: Double, _ y: Double, facing a: Double) {
        var g = ctx
        g.translateBy(x: camera.point(x, y).x, y: camera.point(x, y).y)
        g.rotate(by: .radians(a))
        let u = camera.scale
        // The Stack: a few logs and haunches strapped behind.
        let shown = min(engine.carried, 10)
        for k in 0..<shown {
            let isMeat = k >= min(engine.carriedWood, 10)
            let row = Double(k / 2), col = Double(k % 2)
            g.fill(Path(roundedRect: CGRect(x: (-3.2 - row * 0.55) * u, y: (-1.2 + col * 1.2) * u, width: 0.9 * u, height: 1.1 * u),
                        cornerRadius: 0.3 * u),
                   with: .color(isMeat ? Color(red: 0.78, green: 0.25, blue: 0.22) : Color(red: 0.55, green: 0.36, blue: 0.2)))
        }
        // Body and hat.
        g.fill(Path(ellipseIn: CGRect(x: -2 * u, y: -2 * u, width: 4 * u, height: 4 * u)), with: .color(tint))
        g.stroke(Path(ellipseIn: CGRect(x: -2 * u, y: -2 * u, width: 4 * u, height: 4 * u)), with: .color(.white), lineWidth: 1)
        g.fill(Path(ellipseIn: CGRect(x: -1.2 * u, y: -1.2 * u, width: 2.4 * u, height: 2.4 * u)),
               with: .color(Color(red: 0.45, green: 0.32, blue: 0.22)))
        // The ax swings forward when it strikes.
        let swing = engine.swingTimer > 0 ? -0.9 : 0.5
        var ax = g
        ax.rotate(by: .radians(swing))
        ax.stroke(Path { $0.move(to: CGPoint(x: 1 * u, y: 1.2 * u)); $0.addLine(to: CGPoint(x: 4.2 * u, y: 1.2 * u)) },
                  with: .color(Color(red: 0.45, green: 0.30, blue: 0.16)), lineWidth: 0.6 * u)
        ax.fill(Path(roundedRect: CGRect(x: 3.4 * u, y: 0.2 * u, width: 1.4 * u, height: 1.6 * u), cornerRadius: 0.3 * u),
                with: .color(Color(red: 0.75, green: 0.78, blue: 0.82)))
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

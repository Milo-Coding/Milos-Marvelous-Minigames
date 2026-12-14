import SwiftUI

/// Draws one frame of a hero defense field through the Camera.
struct FieldPainter {
    typealias Engine = HeroDefenseEngine

    let ctx: GraphicsContext
    let camera: Camera
    let engine: Engine
    let tint: Color
    let fx: GameFX

    private var isIce: Bool { engine.variant == .iceSurvive }
    private var time: Double { fx.time }

    /// Namespaces for the things the effects keep track of.
    private enum Watch: Int { case enemies, pickups, trees, base, hero, walls }

    func paint() {
        watch()
        paintGround()
        paintFrost()
        paintPads()
        paintBase()
        paintPickups()
        paintStanding()
        paintProjectiles()
        fx.draw(in: ctx, unit: camera.scale) { camera.point($0, $1) }
        paintNight()
        paintSnowfall()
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

    // MARK: - Effects bookkeeping

    private func watch() {
        fx.track(Watch.enemies.rawValue, engine.enemies.map {
            GameFX.Tracked(id: $0.id, x: $0.x, y: $0.y - $0.kind.radius * 0.8, hp: $0.hp, color: enemyColor($0.kind), size: $0.kind.radius * 0.6)
        }, onGone: { t in
            fx.puff(t)
            if t.size > 3 { fx.shake(5, for: 0.35) }
        })
        fx.track(Watch.pickups.rawValue, engine.pickups.map {
            GameFX.Tracked(id: $0.id, x: $0.x, y: $0.y, hp: 1,
                           color: $0.resource == .meat ? Color(red: 0.85, green: 0.3, blue: 0.25) : Color(red: 1, green: 0.85, blue: 0.25), size: 1.2)
        }, onGone: { t in
            fx.burst(t.x, t.y, color: t.color, count: 6, speed: 6...14, size: 0.25...0.45, life: 0.25...0.45, look: .spark, drag: 4)
            fx.ring(t.x, t.y, radius: 2.5, color: t.color, life: 0.3)
        })
        fx.track(Watch.trees.rawValue, engine.trees.enumerated().map { i, t in
            GameFX.Tracked(id: i, x: t.x, y: t.y - 2, hp: Double(t.wood), color: Color(red: 0.62, green: 0.42, blue: 0.24), size: 1)
        }, onHit: { t in
            fx.burst(t.x, t.y, color: t.color, count: 6, speed: 8...16, size: 0.25...0.45, life: 0.4...0.6, look: .chunk, gravity: 40, drag: 1.5, upward: 8)
            fx.burst(t.x, t.y - 3, color: .white, count: 5, speed: 2...6, size: 0.3...0.6, life: 0.5...0.9, look: .dot, gravity: 8, drag: 1)
        })
        fx.track(Watch.base.rawValue, [GameFX.Tracked(id: 0, x: Engine.baseX, y: Engine.baseY, hp: engine.baseHP, color: .gray, size: 3)],
                 onHit: { _ in })
        fx.track(Watch.hero.rawValue, engine.isHeroUp
                 ? [GameFX.Tracked(id: 0, x: engine.heroX, y: engine.heroY - 2, hp: engine.heroHP, color: tint, size: 2)] : [],
                 onGone: { t in
                     fx.puff(t)
                     fx.shake(6, for: 0.4)
                 })
        fx.track(Watch.walls.rawValue, engine.pads.enumerated().compactMap { i, p in
            p.upgrade == .barricade && p.level > 0 ? GameFX.Tracked(id: i, x: p.x, y: p.y - 1, hp: p.hp, color: Color(red: 0.6, green: 0.4, blue: 0.22), size: 1.5) : nil
        }, onHit: { t in
            fx.burst(t.x, t.y, color: t.color, count: 3, speed: 6...12, size: 0.25...0.4, life: 0.3...0.5, look: .chunk, gravity: 40, upward: 6)
        })
    }

    // MARK: - Ground

    private static func scatter(_ seed: UInt64, _ n: Int) -> [(Double, Double, Double)] {
        var g = SeededGenerator(seed: seed)
        return (0..<n).map { _ in
            (Double.random(in: 0..<Engine.width, using: &g), Double.random(in: 0..<Engine.height, using: &g),
             Double.random(in: 0..<1, using: &g))
        }
    }

    /// Grass tufts or snow ridges at fixed spots, so the ground shows movement.
    private static let tufts = scatter(42, 520)
    /// Big soft patches of lighter and darker ground.
    private static let patches = scatter(7, 70)
    /// Flowers, pebbles and sparkles.
    private static let specks = scatter(99, 260)

    private func visible(_ x: Double, _ y: Double, margin: Double = 6) -> Bool {
        x > camera.originX - margin && x < camera.originX + camera.viewW + margin
            && y > camera.originY - margin && y < camera.originY + camera.viewH + margin
    }

    private func paintGround() {
        let field = camera.rect(Engine.width / 2, Engine.height / 2, Engine.width / 2, Engine.height / 2)
        let outside = isIce ? Color(red: 0.36, green: 0.46, blue: 0.56) : Color(red: 0.16, green: 0.29, blue: 0.16)
        let ground = isIce ? Color(red: 0.92, green: 0.95, blue: 0.99) : Color(red: 0.43, green: 0.67, blue: 0.33)
        ctx.fill(Path(CGRect(x: -2000, y: -2000, width: 5000, height: 5000)), with: .color(outside))
        ctx.fill(Path(field), with: .color(ground))

        // Patches of light and shade.
        for (x, y, k) in Self.patches where visible(x, y, margin: 16) {
            let r = 8 + k * 10
            let c: Color = isIce
                ? (k > 0.5 ? Color(red: 0.78, green: 0.86, blue: 0.96) : .white)
                : (k > 0.5 ? Color(red: 0.36, green: 0.58, blue: 0.27) : Color(red: 0.52, green: 0.74, blue: 0.38))
            ctx.fill(Path(ellipseIn: camera.rect(x, y, r, r * 0.7)),
                     with: .radialGradient(Gradient(colors: [c.opacity(0.55), c.opacity(0)]),
                                           center: camera.point(x, y), startRadius: 0, endRadius: camera.len(r)))
        }

        // Tufts: three blades of grass, or a little drift ridge in the snow.
        var light = Path(), dark = Path()
        for (x, y, k) in Self.tufts where visible(x, y) {
            let c = camera.point(x, y)
            let u = camera.scale * (0.6 + 0.5 * k)
            if isIce {
                var p = Path()
                p.move(to: CGPoint(x: c.x - u * 1.2, y: c.y))
                p.addQuadCurve(to: CGPoint(x: c.x + u * 1.2, y: c.y), control: CGPoint(x: c.x, y: c.y - u * 0.9))
                if k > 0.5 { dark.addPath(p) } else { light.addPath(p) }
            } else {
                let sway = sin(time * 1.6 + x * 0.3) * u * 0.15
                var p = Path()
                for dx in [-0.5, 0.0, 0.5] {
                    p.move(to: CGPoint(x: c.x + dx * u * 0.6, y: c.y))
                    p.addLine(to: CGPoint(x: c.x + dx * u * 1.2 + sway, y: c.y - u * (dx == 0 ? 1.4 : 1.0)))
                }
                if k > 0.5 { dark.addPath(p) } else { light.addPath(p) }
            }
        }
        let width = max(1, camera.scale * 0.28)
        ctx.stroke(dark, with: .color(isIce ? Color(red: 0.7, green: 0.8, blue: 0.92) : Color(red: 0.27, green: 0.5, blue: 0.2)),
                   style: StrokeStyle(lineWidth: width, lineCap: .round))
        ctx.stroke(light, with: .color(isIce ? Color(red: 0.8, green: 0.87, blue: 0.95) : Color(red: 0.55, green: 0.78, blue: 0.38)),
                   style: StrokeStyle(lineWidth: width, lineCap: .round))

        // Flowers and pebbles, or glints in the snow.
        for (x, y, k) in Self.specks where visible(x, y) {
            if isIce {
                let tw = 0.5 + 0.5 * sin(time * 3 + k * 40)
                if k < 0.6 {
                    ctx.fill(Path(ellipseIn: camera.rect(x, y, 0.22)), with: .color(.white.opacity(0.4 + 0.6 * tw)))
                } else {
                    let r = camera.rect(x, y, 0.7, 0.45)
                    ctx.shaded(Path(ellipseIn: r), in: r, Color(red: 0.55, green: 0.6, blue: 0.68))
                }
            } else if k < 0.35 {
                let r = camera.rect(x, y, 0.55, 0.38)
                ctx.shaded(Path(ellipseIn: r), in: r, Color(red: 0.62, green: 0.6, blue: 0.56))
            } else {
                let petal: Color = k < 0.6 ? .white : k < 0.8 ? Color(red: 1, green: 0.85, blue: 0.3) : Color(red: 0.95, green: 0.55, blue: 0.75)
                ctx.fill(starPath(center: camera.point(x, y), outer: camera.len(0.45), inner: camera.len(0.2), points: 5),
                         with: .color(petal))
                ctx.fill(Path(ellipseIn: camera.rect(x, y, 0.15)), with: .color(Color(red: 0.95, green: 0.7, blue: 0.2)))
            }
        }

        // A soft inner shadow along the field's edge.
        ctx.stroke(Path(field), with: .color(.black.opacity(0.18)), lineWidth: camera.len(3))
        ctx.stroke(Path(field), with: .color(.black.opacity(0.3)), lineWidth: 2)

        // A trodden yard around the Base.
        let yard = isIce ? Color(red: 0.72, green: 0.74, blue: 0.80) : Color(red: 0.72, green: 0.60, blue: 0.40)
        ctx.fill(Path(ellipseIn: camera.rect(Engine.baseX, Engine.baseY, Engine.homeRadius)),
                 with: .radialGradient(Gradient(stops: [.init(color: yard.opacity(0.75), location: 0),
                                                        .init(color: yard.opacity(0.6), location: 0.75),
                                                        .init(color: yard.opacity(0), location: 1)]),
                                       center: camera.point(Engine.baseX, Engine.baseY), startRadius: 0,
                                       endRadius: camera.len(Engine.homeRadius)))
    }

    private func paintFrost() {
        let frost = engine.level(.frost)
        guard frost > 0 else { return }
        let r = engine.frostRadius()
        let c = camera.point(Engine.baseX, Engine.baseY)
        let ring = Path(ellipseIn: camera.rect(Engine.baseX, Engine.baseY, r))
        ctx.fill(ring, with: .radialGradient(Gradient(colors: [.cyan.opacity(0), .cyan.opacity(0.06), .cyan.opacity(0.2)]),
                                             center: c, startRadius: 0, endRadius: camera.len(r)))
        ctx.stroke(ring, with: .color(.cyan.opacity(0.55)),
                   style: StrokeStyle(lineWidth: 1.5, dash: [5, 5], dashPhase: CGFloat(time * 10)))
    }

    // MARK: - Pads

    private func paintPads() {
        for pad in engine.pads where visible(pad.x, pad.y, margin: 10) {
            let locked = pad.unlockAt > engine.level(.base)
            if (pad.upgrade == .barricade || pad.upgrade == .post) && pad.level > 0 {
                continue // Drawn standing, in depth order.
            }
            let r = Engine.padRadius
            let rect = camera.rect(pad.x, pad.y, r)
            let circle = Path(ellipseIn: rect)
            let resting = pad.rest > 0
            ctx.groundShadow(camera.rect(pad.x, pad.y + 0.8, r * 1.05, r * 0.9), opacity: 0.25)
            // A round stone plate with a rim.
            let stone = isIce ? Color(red: 0.78, green: 0.83, blue: 0.9) : Color(red: 0.86, green: 0.83, blue: 0.76)
            ctx.shaded(circle, in: rect, stone.opacity(locked || resting ? 0.55 : 1),
                       outline: .black.opacity(0.25), lineWidth: 1)
            let inner = rect.insetBy(dx: camera.len(0.9), dy: camera.len(0.9))
            ctx.fill(Path(ellipseIn: inner), with: .color(stone.darker(0.08).opacity(locked || resting ? 0.5 : 1)))
            if !locked {
                let pulse = 0.5 + 0.5 * sin(time * 3 + pad.x)
                ctx.stroke(Path(ellipseIn: inner), with: .color(tint.opacity(0.35 + 0.4 * pulse)), lineWidth: camera.len(0.35))
            }
            ctx.stroke(circle, with: .color(locked ? .gray : tint.opacity(0.9)),
                       style: StrokeStyle(lineWidth: 2, dash: locked ? [4, 3] : []))
            let price = engine.price(pad)
            if let price, pad.paid > 0 {
                var arc = Path()
                arc.addArc(center: camera.point(pad.x, pad.y), radius: camera.len(r),
                           startAngle: .degrees(-90), endAngle: .degrees(-90 + 360 * Double(pad.paid) / Double(price.amount)),
                           clockwise: false)
                ctx.stroke(arc, with: .color(.orange.opacity(0.5)), style: StrokeStyle(lineWidth: 8, lineCap: .round))
                ctx.stroke(arc, with: .color(.yellow), style: StrokeStyle(lineWidth: 4, lineCap: .round))
            }
            let symbol = isIce && pad.upgrade == .hero ? "figure.walk" : Self.padIcon(pad.upgrade)
            var icon = ctx.resolve(Image(systemName: locked ? "lock.fill" : symbol))
            icon.shading = .color(locked ? .gray : tint.darker(0.1))
            ctx.draw(icon, in: camera.rect(pad.x, pad.y - 0.8, 2.6))
            let caption: String = if locked { "Base \(pad.unlockAt)" }
                else if pad.upgrade == .repair { "Repair" }
                else if pad.level > 0 { "Lv \(pad.level)" }
                else { pad.upgrade == .barricade || pad.upgrade == .post ? "Build" : "New" }
            ctx.draw(Text(caption)
                .font(.system(size: camera.len(1.9), weight: .bold, design: .rounded))
                .foregroundStyle(.black.opacity(0.7)), at: camera.point(pad.x, pad.y + 2.8))
            guard !locked else { continue }
            priceTag(pad, price, at: pad.y - r - 2)
        }
    }

    private func priceTag(_ pad: Engine.Pad, _ price: Engine.Price?, at y: Double) {
        let text: String = if let price { "\(price.amount - pad.paid) \(Self.resourceName(price.resource))" } else { "MAX" }
        let c = camera.point(pad.x, y)
        let font = Font.system(size: camera.len(2.2), weight: .heavy, design: .rounded)
        ctx.draw(Text(text).font(font).foregroundStyle(.black.opacity(0.45)), at: CGPoint(x: c.x + 1, y: c.y + 1))
        ctx.draw(Text(text).font(font).foregroundStyle(isIce ? Color(red: 0.2, green: 0.25, blue: 0.35) : .white), at: c)
    }

    /// A built Barricade (a short wall of stakes) or Spear Post, standing on
    /// its Build Spot so the Hero can still upgrade it there.
    private func paintBuilt(_ pad: Engine.Pad, index: Int) {
        let wood = Color(red: 0.6, green: 0.4, blue: 0.22)
        let dark = Color(red: 0.36, green: 0.22, blue: 0.11)
        let flash = fx.flash(Watch.walls.rawValue, index)
        if pad.upgrade == .barricade {
            let broken = pad.hp <= 0
            let a = atan2(pad.y - Engine.baseY, pad.x - Engine.baseX) + .pi / 2
            ctx.groundShadow(camera.rect(pad.x, pad.y + 0.5, 6.5, 2), opacity: 0.3)
            let order = (-3...3).sorted { sin(a) * Double($0) < sin(a) * Double($1) }
            for k in order {
                let x = pad.x + cos(a) * Double(k) * 1.6, y = pad.y + sin(a) * Double(k) * 1.6
                let h = broken ? 1.2 : 3.2 + Double((k + 7) % 3) * 0.4
                let feet = camera.point(x, y)
                let w = camera.len(0.65)
                var stake = Path()
                stake.move(to: CGPoint(x: feet.x - w, y: feet.y))
                stake.addLine(to: CGPoint(x: feet.x - w, y: feet.y - camera.len(h)))
                stake.addLine(to: CGPoint(x: feet.x, y: feet.y - camera.len(h + 1)))
                stake.addLine(to: CGPoint(x: feet.x + w, y: feet.y - camera.len(h)))
                stake.addLine(to: CGPoint(x: feet.x + w, y: feet.y))
                stake.closeSubpath()
                let c = wood.mix(with: .white, by: flash * 0.8)
                ctx.fill(stake, with: .linearGradient(Gradient(colors: [c.lighter(0.2), c, c.darker(0.3)]),
                                                      startPoint: CGPoint(x: feet.x - w, y: feet.y), endPoint: CGPoint(x: feet.x + w, y: feet.y)))
                ctx.stroke(stake, with: .color(dark.opacity(broken ? 0.4 : 1)), lineWidth: 1)
            }
            if !broken {
                // A lashing across the stakes.
                var rope = Path()
                rope.move(to: camera.point(pad.x - cos(a) * 5, pad.y - sin(a) * 5 - 1.6))
                rope.addLine(to: camera.point(pad.x + cos(a) * 5, pad.y + sin(a) * 5 - 1.6))
                ctx.stroke(rope, with: .color(Color(red: 0.85, green: 0.75, blue: 0.5)), lineWidth: camera.len(0.3))
            }
            healthBar(pad.x, pad.y - 6, width: 9, pad.hp / engine.barricadeMaxHP(pad.level), .brown)
        } else {
            // A wooden platform with crossed spears.
            ctx.groundShadow(camera.rect(pad.x, pad.y + 0.6, 3.8, 1.6), opacity: 0.3)
            let deck = camera.rect(pad.x, pad.y - 1.2, 3.2, 1.6)
            ctx.sheen(Path(roundedRect: deck, cornerRadius: camera.len(0.6)), in: deck, wood, outline: dark, lineWidth: 1.2)
            for side in [-1.0, 1.0] {
                var spear = Path()
                spear.move(to: camera.point(pad.x - side * 2.4, pad.y - 1))
                spear.addLine(to: camera.point(pad.x + side * 2.2, pad.y - 7))
                ctx.stroke(spear, with: .color(dark), style: StrokeStyle(lineWidth: camera.len(0.4), lineCap: .round))
                let tip = camera.point(pad.x + side * 2.2, pad.y - 7)
                ctx.fill(Path(ellipseIn: CGRect(x: tip.x - camera.len(0.5), y: tip.y - camera.len(0.5), width: camera.len(1), height: camera.len(1))),
                         with: .color(Color(white: 0.85)))
            }
            let banner = camera.rect(pad.x, pad.y - 3.2, 1.1, 1.1)
            ctx.shaded(Path(ellipseIn: banner), in: banner, tint, outline: .white, lineWidth: 1)
        }
        ctx.draw(Text("Lv \(pad.level)").font(.system(size: camera.len(1.8), weight: .bold, design: .rounded))
            .foregroundStyle(dark), at: camera.point(pad.x, pad.y + 2.2))
        priceTag(pad, engine.price(pad), at: pad.y - 8.5)
    }

    // MARK: - Trees

    /// A pine seen from the side: a trunk and three tiers of boughs, with
    /// snow on top in Ice Survive. It shivers for a moment when chopped.
    private func paintTree(_ t: Engine.Tree, index: Int) {
        let feet = camera.point(t.x, t.y + 1.5)
        if t.wood == 0 {
            ctx.groundShadow(camera.rect(t.x, t.y + 1.5, 2, 0.8))
            let stump = camera.rect(t.x, t.y + 0.8, 1.2, 0.8)
            ctx.sheen(Path(roundedRect: stump, cornerRadius: camera.len(0.3)), in: stump, Color(red: 0.5, green: 0.33, blue: 0.18),
                      outline: Color(red: 0.3, green: 0.18, blue: 0.08), lineWidth: 1)
            let top = camera.rect(t.x, t.y, 1.2, 0.45)
            ctx.fill(Path(ellipseIn: top), with: .color(Color(red: 0.85, green: 0.7, blue: 0.48)))
            ctx.stroke(Path(ellipseIn: top.insetBy(dx: top.width * 0.25, dy: top.height * 0.25)),
                       with: .color(Color(red: 0.6, green: 0.42, blue: 0.24)), lineWidth: 0.8)
            return
        }
        let size = 2.6 + 0.35 * Double(t.wood)
        let shiver = fx.flash(Watch.trees.rawValue, index)
        let sway = sin(time * 1.3 + t.x) * 0.15 + sin(time * 60) * shiver * 0.6
        ctx.groundShadow(camera.rect(t.x + 0.6, t.y + 1.5, size * 0.9, size * 0.32), opacity: 0.3)
        let u = camera.scale
        let trunk = CGRect(x: feet.x - 0.5 * u, y: feet.y - size * 0.7 * u, width: 1 * u, height: size * 0.7 * u)
        ctx.sheen(Path(roundedRect: trunk, cornerRadius: 0.3 * u), in: trunk, Color(red: 0.45, green: 0.29, blue: 0.16))
        let pine = isIce ? Color(red: 0.14, green: 0.38, blue: 0.3) : Color(red: 0.16, green: 0.42, blue: 0.22)
        for tier in 0..<3 {
            let k = Double(tier)
            let w = size * (1.0 - k * 0.24)
            let base = size * (0.45 + k * 0.62)
            let top = base + size * 0.95
            let bx = feet.x + CGFloat(sway * k * 0.5) * u
            let tx = feet.x + CGFloat(sway * (k + 1)) * u
            var bough = Path()
            bough.move(to: CGPoint(x: bx - w * u, y: feet.y - base * u))
            bough.addQuadCurve(to: CGPoint(x: bx + w * u, y: feet.y - base * u),
                               control: CGPoint(x: bx, y: feet.y - (base - 0.6) * u))
            bough.addLine(to: CGPoint(x: tx, y: feet.y - top * u))
            bough.closeSubpath()
            let c = pine.lighter(0.08 * k)
            ctx.fill(bough, with: .linearGradient(Gradient(colors: [c.lighter(0.15), c, c.darker(0.35)]),
                                                  startPoint: CGPoint(x: bx - w * u, y: 0), endPoint: CGPoint(x: bx + w * u, y: 0)))
            ctx.stroke(bough, with: .color(pine.darker(0.5)), lineWidth: 0.8)
            if isIce {
                var snow = Path()
                snow.move(to: CGPoint(x: tx, y: feet.y - top * u))
                snow.addLine(to: CGPoint(x: tx - w * 0.5 * u, y: feet.y - (top - size * 0.48) * u))
                snow.addQuadCurve(to: CGPoint(x: tx + w * 0.45 * u, y: feet.y - (top - size * 0.45) * u),
                                  control: CGPoint(x: tx, y: feet.y - (top - size * 0.3) * u))
                snow.closeSubpath()
                ctx.fill(snow, with: .color(.white.opacity(0.95)))
            }
        }
    }

    // MARK: - Night and weather

    private func paintNight() {
        guard engine.isNight else { return }
        // Darkness everywhere but the firelight around the Base, which flickers.
        let flicker = 1 + sin(time * 9) * 0.015 + sin(time * 23) * 0.01
        let night = Color(red: 0.03, green: 0.05, blue: 0.18)
        ctx.fill(Path(CGRect(x: -2000, y: -2000, width: 5000, height: 5000)),
                 with: .radialGradient(Gradient(stops: [.init(color: night.opacity(0), location: 0.5),
                                                        .init(color: night.opacity(0.48), location: 1)]),
                                       center: camera.point(Engine.baseX, Engine.baseY), startRadius: 0,
                                       endRadius: camera.len((Engine.homeRadius + 20) * flicker)))
    }

    /// Light snow drifting down over Ice Survive, in screen space.
    private func paintSnowfall() {
        guard isIce else { return }
        let w = Double(camera.len(camera.viewW)), h = Double(camera.len(camera.viewH))
        guard w > 0, h > 0 else { return }
        var flakes = Path()
        for k in 0..<60 {
            let seed = Double(k) * 12.9898
            let n: Double = abs((sin(seed) * 43758.5453).truncatingRemainder(dividingBy: 1))
            let speed: Double = 18 + n * 26
            let drift: Double = sin(time * 0.8 + seed) * 12
            let x: Double = (n * w + drift + w).truncatingRemainder(dividingBy: w)
            let fall: Double = time * speed + abs(cos(seed)) * h * 3
            let y: Double = fall.truncatingRemainder(dividingBy: h + 10) - 5
            let r: Double = 1 + n * 1.4
            flakes.addEllipse(in: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2))
        }
        ctx.fill(flakes, with: .color(.white.opacity(engine.isNight ? 0.6 : 0.85)))
    }

    // MARK: - Base

    private func paintBase() {
        let r = Engine.baseRadius
        let flash = fx.flash(Watch.base.rawValue, 0)
        ctx.groundShadow(camera.rect(Engine.baseX + 1, Engine.baseY + 2, r * 1.15, r * 1.05), opacity: 0.35)
        if isIce {
            paintCamp(r, flash)
        } else {
            paintKeep(r, flash)
        }
        healthBar(Engine.baseX, Engine.baseY - r - 3, width: 16, engine.baseHP / engine.baseMaxHP, .orange)
    }

    /// Bow Rider's Base: a round stone keep with battlements and a roofed tower.
    private func paintKeep(_ r: Double, _ flash: Double) {
        let stone = Color(red: 0.62, green: 0.62, blue: 0.66).mix(with: .white, by: flash * 0.6)
        let rect = camera.rect(Engine.baseX, Engine.baseY, r)
        let wall = Path(ellipseIn: rect)
        ctx.shaded(wall, in: rect, stone, outline: stone.darker(0.5), lineWidth: camera.len(0.5))
        // Courtyard.
        let yard = camera.rect(Engine.baseX, Engine.baseY, r * 0.74)
        ctx.fill(Path(ellipseIn: yard), with: .color(Color(red: 0.6, green: 0.55, blue: 0.45)))
        ctx.stroke(Path(ellipseIn: yard), with: .color(.black.opacity(0.25)), lineWidth: camera.len(0.4))
        // Stone joints on the wall.
        for k in 0..<24 {
            let a = Double(k) / 24 * 2 * .pi
            var j = Path()
            j.move(to: camera.point(Engine.baseX + cos(a) * r * 0.76, Engine.baseY + sin(a) * r * 0.76))
            j.addLine(to: camera.point(Engine.baseX + cos(a) * r * 0.98, Engine.baseY + sin(a) * r * 0.98))
            ctx.stroke(j, with: .color(stone.darker(0.35)), lineWidth: 0.8)
        }
        // Battlements: little blocks lit on top.
        for k in 0..<12 {
            let a = Double(k) / 12 * 2 * .pi
            let b = camera.rect(Engine.baseX + cos(a) * r * 0.92, Engine.baseY + sin(a) * r * 0.92, 1.1)
            ctx.sheen(Path(roundedRect: b, cornerRadius: camera.len(0.25)), in: b, stone.lighter(0.1), outline: stone.darker(0.5), lineWidth: 0.8)
        }
        // Central tower with a cone roof in the team's color.
        let tower = camera.rect(Engine.baseX, Engine.baseY, r * 0.42)
        ctx.shaded(Path(ellipseIn: tower), in: tower, stone.lighter(0.1), outline: stone.darker(0.5), lineWidth: 1)
        let roofR = r * 0.36
        for k in 0..<8 {
            let a0 = Double(k) / 8 * 2 * .pi, a1 = Double(k + 1) / 8 * 2 * .pi
            var seg = Path()
            seg.move(to: camera.point(Engine.baseX, Engine.baseY - 1))
            seg.addLine(to: camera.point(Engine.baseX + cos(a0) * roofR, Engine.baseY + sin(a0) * roofR))
            seg.addLine(to: camera.point(Engine.baseX + cos(a1) * roofR, Engine.baseY + sin(a1) * roofR))
            seg.closeSubpath()
            let lit = cos((a0 + a1) / 2 + 2.3)
            ctx.fill(seg, with: .color(tint.mix(with: lit > 0 ? .white : .black, by: abs(lit) * 0.3)))
        }
        paintFlag(top: -9)
    }

    /// Ice Survive's Base: a ring of upright logs around a hide tent and a fire.
    private func paintCamp(_ r: Double, _ flash: Double) {
        let log = Color(red: 0.6, green: 0.42, blue: 0.25).mix(with: .white, by: flash * 0.6)
        let yard = camera.rect(Engine.baseX, Engine.baseY, r)
        ctx.fill(Path(ellipseIn: yard), with: .color(Color(red: 0.82, green: 0.84, blue: 0.88)))
        // The fire's glow, flickering.
        let fireAt = (Engine.baseX + r * 0.35, Engine.baseY + r * 0.3)
        let glow = 0.65 + 0.15 * sin(time * 11) + 0.1 * sin(time * 17)
        ctx.fill(Path(ellipseIn: camera.rect(fireAt.0, fireAt.1, r * 0.9)),
                 with: .radialGradient(Gradient(colors: [.orange.opacity(glow), .orange.opacity(0)]),
                                       center: camera.point(fireAt.0, fireAt.1), startRadius: 0, endRadius: camera.len(r * 0.9)))
        // The tent.
        let tentR = r * 0.45
        let tc = (Engine.baseX - r * 0.2, Engine.baseY - r * 0.1)
        for k in 0..<6 {
            let a0 = Double(k) / 6 * 2 * .pi, a1 = Double(k + 1) / 6 * 2 * .pi
            var seg = Path()
            seg.move(to: camera.point(tc.0, tc.1 - 1.2))
            seg.addLine(to: camera.point(tc.0 + cos(a0) * tentR, tc.1 + sin(a0) * tentR))
            seg.addLine(to: camera.point(tc.0 + cos(a1) * tentR, tc.1 + sin(a1) * tentR))
            seg.closeSubpath()
            let lit = cos((a0 + a1) / 2 + 2.3)
            ctx.fill(seg, with: .color(Color(red: 0.78, green: 0.62, blue: 0.42).mix(with: lit > 0 ? .white : .black, by: abs(lit) * 0.25)))
            ctx.stroke(seg, with: .color(Color(red: 0.45, green: 0.32, blue: 0.2)), lineWidth: 0.6)
        }
        // Fire: logs and flames.
        let fc = camera.point(fireAt.0, fireAt.1)
        let u = camera.scale
        for a in [0.4, -0.4] {
            var l = Path()
            l.move(to: CGPoint(x: fc.x - cos(a) * 1.6 * u, y: fc.y - sin(a) * 0.6 * u))
            l.addLine(to: CGPoint(x: fc.x + cos(a) * 1.6 * u, y: fc.y + sin(a) * 0.6 * u))
            ctx.stroke(l, with: .color(Color(red: 0.4, green: 0.25, blue: 0.12)), style: StrokeStyle(lineWidth: 0.7 * u, lineCap: .round))
        }
        for (k, col) in [(0, Color.red), (1, Color.orange), (2, Color.yellow)].map({ ($0.0, $0.1) }) {
            let s = 1.0 - Double(k) * 0.28
            let lick = sin(time * (9 + Double(k) * 3)) * 0.25 * u
            var f = Path()
            f.move(to: CGPoint(x: fc.x - 1.1 * s * u, y: fc.y))
            f.addQuadCurve(to: CGPoint(x: fc.x + lick, y: fc.y - 2.8 * s * u), control: CGPoint(x: fc.x - 1.1 * s * u, y: fc.y - 1.6 * s * u))
            f.addQuadCurve(to: CGPoint(x: fc.x + 1.1 * s * u, y: fc.y), control: CGPoint(x: fc.x + 1.1 * s * u, y: fc.y - 1.6 * s * u))
            f.closeSubpath()
            ctx.fill(f, with: .color(col.opacity(0.95)))
        }
        if Int(time * 60) % 7 == 0 {
            fx.emit(.init(look: .dot, x: fireAt.0 + fx.random(-0.6...0.6), y: fireAt.1 - 1.5, vx: fx.random(-1.5...1.5), vy: -fx.random(4...8),
                          gravity: 0, drag: 0.5, life: fx.random(0.6...1.1), size: fx.random(0.15...0.3), color: .orange))
        }
        // The palisade: log ends round the edge, lit from the top left.
        let logs = 22
        for k in 0..<logs {
            let a = Double(k) / Double(logs) * 2 * .pi
            let lr = camera.rect(Engine.baseX + cos(a) * r * 0.95, Engine.baseY + sin(a) * r * 0.95, 1.25)
            ctx.shaded(Path(ellipseIn: lr), in: lr, log, outline: log.darker(0.55), lineWidth: 0.8)
            ctx.stroke(Path(ellipseIn: lr.insetBy(dx: lr.width * 0.28, dy: lr.height * 0.28)), with: .color(log.darker(0.3)), lineWidth: 0.6)
            ctx.fill(Path(ellipseIn: CGRect(x: lr.minX + lr.width * 0.15, y: lr.minY, width: lr.width * 0.7, height: lr.height * 0.35)),
                     with: .color(.white.opacity(0.85)))
        }
        paintFlag(top: -8)
    }

    /// A pole with a flag that ripples in the wind.
    private func paintFlag(top: Double) {
        var pole = Path()
        pole.move(to: camera.point(Engine.baseX, Engine.baseY - 1))
        pole.addLine(to: camera.point(Engine.baseX, Engine.baseY + top))
        ctx.stroke(pole, with: .color(Color(red: 0.3, green: 0.22, blue: 0.15)), style: StrokeStyle(lineWidth: camera.len(0.35), lineCap: .round))
        var flag = Path()
        let steps = 8
        let len = 4.8, h = 2.6
        for k in 0...steps {
            let f = Double(k) / Double(steps)
            let wave = sin(time * 6 - f * 5) * 0.5 * f
            let pt = camera.point(Engine.baseX + f * len, Engine.baseY + top + wave + f * 0.4)
            if k == 0 { flag.move(to: pt) } else { flag.addLine(to: pt) }
        }
        for k in stride(from: steps, through: 0, by: -1) {
            let f = Double(k) / Double(steps)
            let wave = sin(time * 6 - f * 5) * 0.5 * f
            flag.addLine(to: camera.point(Engine.baseX + f * len, Engine.baseY + top + h + wave - f * 0.4))
        }
        flag.closeSubpath()
        let a = camera.point(Engine.baseX, Engine.baseY + top), b = camera.point(Engine.baseX + len, Engine.baseY + top)
        ctx.fill(flag, with: .linearGradient(Gradient(colors: [tint.darker(0.2), tint.lighter(0.15), tint.darker(0.1)]), startPoint: a, endPoint: b))
        ctx.stroke(flag, with: .color(tint.darker(0.5)), lineWidth: 0.8)
        ctx.fill(Path(ellipseIn: camera.rect(Engine.baseX, Engine.baseY + top, 0.45)), with: .color(Color(red: 0.95, green: 0.8, blue: 0.3)))
    }

    private func healthBar(_ x: Double, _ y: Double, width: Double, _ fraction: Double, _ color: Color) {
        ctx.healthBar(camera.rect(x, y, width / 2, 0.6), fraction, color)
    }

    // MARK: - Pickups

    private func paintPickups() {
        for p in engine.pickups where visible(p.x, p.y) {
            let hover = sin(time * 4 + Double(p.id)) * 0.35
            if p.resource == .meat {
                paintMeat(p, hover)
                continue
            }
            let r = p.value >= 10 ? 1.7 : 1.2
            ctx.groundShadow(camera.rect(p.x, p.y + r * 0.7, r, r * 0.35), opacity: 0.3)
            // A coin turning: its width breathes.
            let turn = 0.55 + 0.45 * abs(cos(time * 3 + Double(p.id)))
            let rect = camera.rect(p.x, p.y - 0.6 + hover, r * turn, r)
            let gold = Color(red: 1, green: 0.8, blue: 0.2)
            ctx.shaded(Path(ellipseIn: rect), in: rect, gold, outline: Color(red: 0.65, green: 0.45, blue: 0.05), lineWidth: 1)
            ctx.stroke(Path(ellipseIn: rect.insetBy(dx: rect.width * 0.22, dy: rect.height * 0.22)),
                       with: .color(Color(red: 0.8, green: 0.55, blue: 0.1)), lineWidth: 0.8)
            ctx.fill(Path(ellipseIn: CGRect(x: rect.minX + rect.width * 0.25, y: rect.minY + rect.height * 0.15,
                                            width: rect.width * 0.2, height: rect.height * 0.25)), with: .color(.white.opacity(0.85)))
        }
    }

    /// A haunch of meat on the bone.
    private func paintMeat(_ p: Engine.Pickup, _ hover: Double) {
        let r = p.value >= 5 ? 1.6 : 1.2
        ctx.groundShadow(camera.rect(p.x, p.y + r * 0.7, r * 1.2, r * 0.4), opacity: 0.3)
        let y = p.y - 0.5 + hover
        var bone = Path()
        bone.move(to: camera.point(p.x, y))
        bone.addLine(to: camera.point(p.x + r * 1.3, y - r * 1.3))
        let boneColor = Color(red: 0.97, green: 0.94, blue: 0.86)
        ctx.stroke(bone, with: .color(boneColor), style: StrokeStyle(lineWidth: camera.len(0.6), lineCap: .round))
        for (dx, dy) in [(0.25, -0.05), (-0.05, 0.25)] {
            ctx.fill(Path(ellipseIn: camera.rect(p.x + r * 1.3 + dx * r, y - r * 1.3 + dy * r, r * 0.28)), with: .color(boneColor))
        }
        let rect = camera.rect(p.x - r * 0.2, y + r * 0.2, r, r * 0.85)
        ctx.shaded(Path(ellipseIn: rect), in: rect, Color(red: 0.8, green: 0.28, blue: 0.22),
                   outline: Color(red: 0.45, green: 0.1, blue: 0.08), lineWidth: 1)
        ctx.fill(Path(ellipseIn: CGRect(x: rect.minX + rect.width * 0.2, y: rect.minY + rect.height * 0.15, width: rect.width * 0.3, height: rect.height * 0.2)),
                 with: .color(.white.opacity(0.5)))
    }

    // MARK: - Standing things, in depth order

    private enum Standing {
        case enemy(Engine.Enemy), hero, tree(Engine.Tree, Int), built(Engine.Pad, Int)
    }

    private func paintStanding() {
        var all: [(Double, Standing)] = []
        for e in engine.enemies where visible(e.x, e.y, margin: 10) { all.append((e.y, .enemy(e))) }
        for (i, t) in engine.trees.enumerated() where visible(t.x, t.y, margin: 12) { all.append((t.y + 1.5, .tree(t, i))) }
        for (i, p) in engine.pads.enumerated() where (p.upgrade == .barricade || p.upgrade == .post) && p.level > 0 && visible(p.x, p.y, margin: 12) {
            all.append((p.y, .built(p, i)))
        }
        if engine.isHeroUp { all.append((engine.heroY, .hero)) }
        all.sort { $0.0 < $1.0 }
        for (_, thing) in all {
            switch thing {
            case .enemy(let e): paintEnemy(e)
            case .hero: paintHero()
            case .tree(let t, let i): paintTree(t, index: i)
            case .built(let p, let i): paintBuilt(p, index: i)
            }
        }
    }

    // MARK: - Enemies

    private func enemyColor(_ k: Engine.EnemyKind) -> Color {
        switch k {
        case .raider: Color(red: 0.80, green: 0.25, blue: 0.22)
        case .runner: Color(red: 0.95, green: 0.55, blue: 0.20)
        case .brute: Color(red: 0.50, green: 0.20, blue: 0.22)
        case .warlord: Color(red: 0.40, green: 0.16, blue: 0.52)
        case .wolf: Color(red: 0.55, green: 0.57, blue: 0.62)
        case .bear: Color(red: 0.45, green: 0.30, blue: 0.19)
        case .greatBear: Color(red: 0.92, green: 0.93, blue: 0.96)
        }
    }

    private func paintEnemy(_ e: Engine.Enemy) {
        let r = e.kind.radius
        let m = fx.motion(Watch.enemies.rawValue, e.id)
        let speed = hypot(m.dx, m.dy)
        let moving = speed > 0.01
        // Face the way it walks; standing still, it's striking.
        let facing: Double = abs(m.dx) > 0.002 ? (m.dx > 0 ? 1 : -1) : (Engine.baseX > e.x ? 1 : -1)
        let phase = Double(e.id) * 1.7
        let strike = moving ? 0 : max(0, sin(time * 7 + phase))
        var pose = Sprites.Pose(facing: facing, step: time * (8 + e.kind.speed * 0.5) + phase, moving: moving, attack: strike,
                                flash: fx.flash(Watch.enemies.rawValue, e.id), chill: e.chilled > 0 ? 1 : 0)
        let feet = camera.point(e.x, e.y + r * 0.55)
        let color = enemyColor(e.kind)
        switch e.kind {
        case .raider:
            Sprites.person(ctx, .init(body: color, legs: Color(red: 0.35, green: 0.25, blue: 0.2), head: .hood(color.darker(0.25)),
                                      weapon: .sword), feet: feet, h: camera.len(r * 2.3), pose: pose)
        case .runner:
            pose.step *= 1.3
            Sprites.person(ctx, .init(body: color, legs: Color(red: 0.3, green: 0.25, blue: 0.22), head: .bandana(Color(red: 0.75, green: 0.15, blue: 0.12)),
                                      weapon: .dagger, bulk: 0.85), feet: feet, h: camera.len(r * 2.5), pose: pose)
        case .brute:
            Sprites.person(ctx, .init(body: color, skin: Color(red: 0.72, green: 0.6, blue: 0.5), legs: Color(red: 0.25, green: 0.2, blue: 0.2),
                                      head: .horns(Color(red: 0.45, green: 0.45, blue: 0.5)), weapon: .club, bulk: 1.55,
                                      beard: Color(red: 0.35, green: 0.2, blue: 0.12)),
                           feet: feet, h: camera.len(r * 2.1), pose: pose)
        case .warlord:
            Sprites.person(ctx, .init(body: color, skin: Color(red: 0.8, green: 0.66, blue: 0.55), legs: Color(red: 0.2, green: 0.15, blue: 0.22),
                                      head: .crown, weapon: .ax, shield: Color(red: 0.55, green: 0.15, blue: 0.2),
                                      cape: Color(red: 0.75, green: 0.12, blue: 0.18), bulk: 1.5, beard: Color(red: 0.2, green: 0.15, blue: 0.15)),
                           feet: feet, h: camera.len(r * 2.0), pose: pose)
            aura(e, color)
        case .wolf:
            Sprites.animal(ctx, .init(kind: .wolf, coat: color, belly: Color(red: 0.85, green: 0.86, blue: 0.88)),
                           feet: feet, len: camera.len(r * 2.6), pose: pose)
        case .bear:
            Sprites.animal(ctx, .init(kind: .bear, coat: color, belly: color.lighter(0.25)),
                           feet: feet, len: camera.len(r * 2.4), pose: pose)
        case .greatBear:
            Sprites.animal(ctx, .init(kind: .bear, coat: color, belly: Color(red: 0.8, green: 0.86, blue: 0.95)),
                           feet: feet, len: camera.len(r * 2.4), pose: pose)
            let head = camera.point(e.x + facing * r * 0.95, e.y + r * 0.55 - r * 1.85)
            var g = ctx
            g.translateBy(x: head.x, y: head.y)
            g.scaleBy(x: camera.len(r), y: camera.len(r))
            Sprites.crown(g, center: .zero, width: 0.7)
            aura(e, Color(red: 0.6, green: 0.85, blue: 1))
        }
        if e.chilled > 0, Int(time * 60 + Double(e.id)) % 20 == 0 {
            fx.emit(.init(look: .dot, x: e.x + fx.random(-r...r), y: e.y - r, vx: 0, vy: -2, gravity: 0, drag: 0,
                          life: 0.6, size: 0.3, color: Color(red: 0.7, green: 0.92, blue: 1)))
        }
        if e.hp < e.maxHP {
            healthBar(e.x, e.y - r * 1.75 - 1.2, width: max(5, r * 2.2), e.hp / e.maxHP, .green)
        }
    }

    /// A slow pulsing glow under a boss.
    private func aura(_ e: Engine.Enemy, _ color: Color) {
        let r = e.kind.radius * (1.3 + 0.1 * sin(time * 4))
        ctx.stroke(Path(ellipseIn: camera.rect(e.x, e.y + e.kind.radius * 0.55, r, r * 0.35)),
                   with: .color(color.opacity(0.6)), lineWidth: camera.len(0.4))
    }

    // MARK: - Projectiles

    private func paintProjectiles() {
        for p in engine.projectiles where visible(p.x, p.y) {
            let a = atan2(p.ty - p.y, p.tx - p.x)
            let (cx, cy) = (cos(a), sin(a))
            switch p.kind {
            case .stone:
                // Arcs up: drawn higher mid-flight, with its shadow on the ground.
                ctx.groundShadow(camera.rect(p.x, p.y, 1.3, 0.5), opacity: 0.35)
                let lift = 2.5
                trail(p.x, p.y - lift, cx, cy, length: 5, width: 1.6, color: Color(red: 0.75, green: 0.7, blue: 0.62))
                let r = camera.rect(p.x, p.y - lift, 1.4)
                ctx.shaded(Path(ellipseIn: r), in: r, Color(red: 0.5, green: 0.47, blue: 0.44), outline: .black.opacity(0.5), lineWidth: 1)
            case .spear:
                trail(p.x, p.y, cx, cy, length: 6, width: 0.9, color: .white)
                shaft(p.x, p.y, cx, cy, length: 3.6, wood: Color(red: 0.5, green: 0.33, blue: 0.17), head: Color(white: 0.85), fletch: nil)
            case .arrow, .towerArrow:
                trail(p.x, p.y, cx, cy, length: 5, width: 0.7, color: .white)
                shaft(p.x, p.y, cx, cy, length: 2.8, wood: p.kind == .arrow ? Color(red: 0.45, green: 0.28, blue: 0.12) : Color(white: 0.25),
                      head: Color(white: 0.8), fletch: p.kind == .arrow ? tint : .white)
            }
        }
    }

    /// A fading streak behind something in flight.
    private func trail(_ x: Double, _ y: Double, _ cx: Double, _ cy: Double, length: Double, width: Double, color: Color) {
        var line = Path()
        let from = camera.point(x - cx * length, y - cy * length), to = camera.point(x, y)
        line.move(to: from)
        line.addLine(to: to)
        ctx.stroke(line, with: .linearGradient(Gradient(colors: [color.opacity(0), color.opacity(0.55)]), startPoint: from, endPoint: to),
                   style: StrokeStyle(lineWidth: camera.len(width), lineCap: .round))
    }

    private func shaft(_ x: Double, _ y: Double, _ cx: Double, _ cy: Double, length: Double, wood: Color, head: Color, fletch: Color?) {
        let tail = camera.point(x - cx * length, y - cy * length), tip = camera.point(x, y)
        var line = Path()
        line.move(to: tail)
        line.addLine(to: tip)
        ctx.stroke(line, with: .color(wood), style: StrokeStyle(lineWidth: max(1.2, camera.len(0.35)), lineCap: .round))
        let n = CGPoint(x: -cy, y: cx)
        let u = camera.scale
        var point = Path()
        point.move(to: CGPoint(x: tip.x + cx * 0.7 * u, y: tip.y + cy * 0.7 * u))
        point.addLine(to: CGPoint(x: tip.x + n.x * 0.35 * u, y: tip.y + n.y * 0.35 * u))
        point.addLine(to: CGPoint(x: tip.x - n.x * 0.35 * u, y: tip.y - n.y * 0.35 * u))
        point.closeSubpath()
        ctx.fill(point, with: .color(head))
        if let fletch {
            for s in [-1.0, 1.0] {
                var f = Path()
                f.move(to: tail)
                f.addLine(to: CGPoint(x: tail.x - cx * 0.6 * u + n.x * s * 0.45 * u, y: tail.y - cy * 0.6 * u + n.y * s * 0.45 * u))
                f.addLine(to: CGPoint(x: tail.x + cx * 0.6 * u, y: tail.y + cy * 0.6 * u))
                f.closeSubpath()
                ctx.fill(f, with: .color(fletch))
            }
        }
    }

    // MARK: - Hero

    private func paintHero() {
        let x = engine.heroX, y = engine.heroY, a = engine.heroFacing
        let m = fx.motion(Watch.hero.rawValue, 0)
        let moving = hypot(m.dx, m.dy) > 0.01
        let facing: Double = cos(a) >= 0 ? 1 : -1
        // A ring under the Hero so it's easy to find in a crowd.
        let ringR = isIce ? 2.6 : 4.2
        ctx.stroke(Path(ellipseIn: camera.rect(x, y + 1.6, ringR, ringR * 0.38)), with: .color(tint.opacity(0.85)), lineWidth: camera.len(0.35))
        ctx.fill(Path(ellipseIn: camera.rect(x, y + 1.6, ringR, ringR * 0.38)), with: .color(tint.opacity(0.18)))
        let pose = Sprites.Pose(facing: facing, step: time * (isIce ? 11 : 14), moving: moving,
                                attack: engine.swingTimer > 0 ? 1 - engine.swingTimer / 0.2 : 0,
                                flash: fx.flash(Watch.hero.rawValue, 0))
        switch engine.variant {
        case .bowRider: paintRider(x, y, pose)
        case .iceSurvive: paintWoodcutter(x, y, pose)
        }
        if moving, Int(time * 60) % 5 == 0 {
            fx.emit(.init(look: .smoke, x: x - facing * 1.5, y: y + 1.6, vx: -facing * 3, vy: -1, gravity: 0, drag: 2,
                          life: 0.5, size: isIce ? 0.6 : 0.8, color: isIce ? .white : Color(red: 0.8, green: 0.72, blue: 0.55)))
        }
        healthBar(x, y - (isIce ? 6 : 8), width: 8, engine.heroHP / engine.heroMaxHP, .green)
    }

    /// A woodcutter in a fur hat, ax in hand, with the Stack on its back.
    private func paintWoodcutter(_ x: Double, _ y: Double, _ pose: Sprites.Pose) {
        let feet = camera.point(x, y + 1.6)
        let h = camera.len(6)
        // The Stack: logs and haunches strapped on behind, piling up.
        let shown = min(engine.carried, 12)
        if shown > 0 {
            var g = ctx
            g.translateBy(x: feet.x, y: feet.y)
            g.scaleBy(x: h * pose.facing, y: h)
            let bob = pose.moving ? -abs(sin(pose.step)) * 0.05 : 0
            for k in 0..<shown {
                let isMeat = k >= min(engine.carriedWood, 12)
                let row = Double(k / 2), col = Double(k % 2)
                let r = CGRect(x: -0.42 - col * 0.12, y: -0.5 - row * 0.1 + bob, width: 0.28, height: 0.12)
                let c = isMeat ? Color(red: 0.8, green: 0.28, blue: 0.22) : Color(red: 0.58, green: 0.38, blue: 0.2)
                g.sheen(Path(roundedRect: r, cornerRadius: 0.05), in: r, pose.tone(c), outline: pose.tone(c.darker(0.5)), lineWidth: 0.02)
                if !isMeat {
                    g.fill(Path(ellipseIn: CGRect(x: r.minX - 0.01, y: r.minY, width: 0.08, height: r.height)),
                           with: .color(pose.tone(Color(red: 0.85, green: 0.7, blue: 0.48))))
                }
            }
        }
        Sprites.person(ctx, .init(body: tint, legs: Color(red: 0.35, green: 0.28, blue: 0.22), head: .furHat(Color(red: 0.5, green: 0.36, blue: 0.24)),
                                  weapon: .ax, bulk: 1.15, beard: Color(red: 0.55, green: 0.33, blue: 0.18)),
                       feet: feet, h: h, pose: pose)
    }

    /// A horse side-on, with its rider and bow.
    private func paintRider(_ x: Double, _ y: Double, _ pose: Sprites.Pose) {
        let feet = camera.point(x, y + 1.6)
        let len = camera.len(8)
        Sprites.animal(ctx, .init(kind: .horse, coat: Color(red: 0.55, green: 0.36, blue: 0.2), mane: Color(red: 0.2, green: 0.13, blue: 0.08)),
                       feet: feet, len: len, pose: pose)
        // A saddle blanket in the team's color.
        let bob = pose.moving ? -abs(sin(pose.step)) * 0.04 : 0
        var g = ctx
        g.translateBy(x: feet.x, y: feet.y)
        g.scaleBy(x: len * pose.facing, y: len)
        let blanket = CGRect(x: -0.16, y: -0.66 + bob, width: 0.32, height: 0.16)
        g.sheen(Path(roundedRect: blanket, cornerRadius: 0.04), in: blanket, pose.tone(tint), outline: pose.tone(tint.darker(0.5)), lineWidth: 0.02)
        // The rider sits on top, bobbing with the horse.
        let seat = CGPoint(x: feet.x - len * 0.02 * pose.facing, y: feet.y - len * (0.45 - bob))
        let rider = Sprites.Pose(facing: pose.facing, step: 0, moving: false, attack: pose.attack, flash: pose.flash)
        Sprites.person(ctx, .init(body: tint, legs: Color(red: 0.3, green: 0.26, blue: 0.24), head: .plume(tint.lighter(0.2)), weapon: .bow,
                                  cape: tint.darker(0.35)),
                       feet: seat, h: camera.len(5), pose: rider, shadow: false)
    }
}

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

    func paint(isScene: Bool = false) {
        if !isScene { watch() }
        paintGround()
        paintScenery()
        paintFrost()
        if !isScene { paintPads() }
        paintBase()
        paintPickups()
        paintStanding(isScene: isScene)
        paintProjectiles()
        fx.draw(in: ctx, unit: camera.scale) { camera.point($0, $1) }
        paintFog()
        paintNight()
        paintSnowfall()
    }

    static func padIcon(_ u: Engine.Upgrade, _ isIce: Bool) -> String {
        switch u {
        case .base: isIce ? "flame.fill" : "house.fill"
        case .hero: isIce ? "figure.walk" : "figure.equestrian.sports"
        case .archers, .camp: "scope"
        case .walls: "shield.lefthalf.filled"
        case .catapult: "smallcircle.filled.circle"
        case .frost: "snowflake"
        case .ballista: "arrow.up.right"
        case .land: "map.fill"
        case .mine: "dollarsign.circle.fill"
        case .tower: "eye.fill"
        case .sawmill: "tree.fill"
        case .hut: "fork.knife"
        case .shelter: "person.2.fill"
        case .repair: "hammer.fill"
        case .barricade: "square.split.bottomrightquarter.fill"
        }
    }

    /// Things that stand on their Plot once built.
    private static func isBuilding(_ u: Engine.Upgrade) -> Bool {
        switch u {
        case .base, .hero, .archers, .walls, .repair, .land: false
        default: true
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
        fx.track(Watch.base.rawValue, [GameFX.Tracked(id: 0, x: engine.baseX, y: engine.baseY, hp: engine.baseHP, color: .gray, size: 3)],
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

    /// Spots over the whole field, from 0 to 1, with a number of their own.
    private static func scatter(_ seed: UInt64, _ n: Int) -> [(Double, Double, Double)] {
        var g = SeededGenerator(seed: seed)
        return (0..<n).map { _ in
            (Double.random(in: 0..<1, using: &g), Double.random(in: 0..<1, using: &g), Double.random(in: 0..<1, using: &g))
        }
    }

    /// Grass tufts or snow ridges at fixed spots, so the ground shows movement.
    private static let tufts = scatter(42, 1100)
    /// Big soft patches of lighter and darker ground.
    private static let patches = scatter(7, 160)
    /// Flowers, pebbles and sparkles.
    private static let specks = scatter(99, 560)
    /// Trees, rocks and ruins that are only there to look at.
    private static let props = scatter(5, 420)

    private func spots(_ list: [(Double, Double, Double)], margin: Double = 6) -> [(Double, Double, Double)] {
        list.compactMap { x, y, k in
            let fx = x * engine.width, fy = y * engine.height
            return visible(fx, fy, margin: margin) ? (fx, fy, k) : nil
        }
    }

    /// The Land a spot lies in, or nil at home and in the corners.
    private func side(_ x: Double, _ y: Double) -> Engine.Side? {
        isIce ? nil : Engine.Side.allCases.first { engine.area($0).contains(x, y) }
    }
    private func isCorner(_ x: Double, _ y: Double) -> Bool { !isIce && !engine.home.contains(x, y) && side(x, y) == nil }

    private func rect(_ a: Engine.Area) -> CGRect {
        camera.rect((a.minX + a.maxX) / 2, (a.minY + a.maxY) / 2, (a.maxX - a.minX) / 2, (a.maxY - a.minY) / 2)
    }

    private static func groundColor(_ side: Engine.Side?) -> Color {
        switch side {
        case nil: Color(red: 0.43, green: 0.67, blue: 0.33)
        case .north: Color(red: 0.33, green: 0.55, blue: 0.36)
        case .east: Color(red: 0.72, green: 0.62, blue: 0.45)
        case .south: Color(red: 0.55, green: 0.74, blue: 0.36)
        case .west: Color(red: 0.5, green: 0.56, blue: 0.42)
        }
    }

    private func visible(_ x: Double, _ y: Double, margin: Double = 6) -> Bool {
        x > camera.originX - margin && x < camera.originX + camera.viewW + margin
            && y > camera.originY - margin && y < camera.originY + camera.viewH + margin
    }

    private func paintGround() {
        let field = camera.rect(engine.width / 2, engine.height / 2, engine.width / 2, engine.height / 2)
        let outside = isIce ? Color(red: 0.36, green: 0.46, blue: 0.56) : Self.forest
        let ground = isIce ? Color(red: 0.92, green: 0.95, blue: 0.99) : Color(red: 0.43, green: 0.67, blue: 0.33)
        ctx.fill(Path(CGRect(x: -2000, y: -2000, width: 5000, height: 5000)), with: .color(outside))
        if isIce {
            ctx.fill(Path(field), with: .color(ground))
        } else {
            for side in Engine.Side.allCases { ctx.fill(Path(rect(engine.area(side))), with: .color(Self.groundColor(engine.isOpen(side) ? side : nil))) }
            // A hair wider, so no seam shows at the borders.
            ctx.fill(Path(rect(engine.home).insetBy(dx: -1, dy: -1)), with: .color(ground))
            paintBorders()
            paintRoads()
        }

        // Patches of light and shade.
        for (x, y, k) in spots(Self.patches, margin: 16) {
            let land = side(x, y)
            let r = 8 + k * 10
            let c: Color = isIce
                ? (k > 0.5 ? Color(red: 0.78, green: 0.86, blue: 0.96) : .white)
                : (k > 0.5 ? Self.groundColor(land).darker(0.14) : Self.groundColor(land).lighter(0.14))
            ctx.fill(Path(ellipseIn: camera.rect(x, y, r, r * 0.7)),
                     with: .radialGradient(Gradient(colors: [c.opacity(0.55), c.opacity(0)]),
                                           center: camera.point(x, y), startRadius: 0, endRadius: camera.len(r)))
        }

        // Tufts: three blades of grass, or a little drift ridge in the snow.
        var light = Path(), dark = Path()
        for (x, y, k) in spots(Self.tufts) where side(x, y) != .east {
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
        for (x, y, k) in spots(Self.specks) {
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

        if isIce {
            // A soft inner shadow along the field's edge, and the thawed circle.
            ctx.stroke(Path(field), with: .color(.black.opacity(0.18)), lineWidth: camera.len(3))
            let w = engine.warmth, c = camera.point(engine.baseX, engine.baseY), thaw = Color(red: 0.66, green: 0.6, blue: 0.5)
            let circle = Path(ellipseIn: camera.rect(engine.baseX, engine.baseY, w))
            ctx.fill(circle, with: .radialGradient(Gradient(stops: [.init(color: thaw.opacity(0.75), location: 0), .init(color: thaw.opacity(0.55), location: 0.8),
                                                                    .init(color: thaw.opacity(0.25), location: 1)]), center: c, startRadius: 0, endRadius: camera.len(w)))
            ctx.stroke(circle, with: .color(.orange.opacity(0.35 + 0.1 * sin(time * 3))), lineWidth: camera.len(1.4))
            ctx.stroke(circle, with: .color(.orange.opacity(0.85)), style: StrokeStyle(lineWidth: camera.len(0.5), dash: [camera.len(2.4), camera.len(1.8)]))
        }

        // A trodden yard around the Base.
        let yard = isIce ? Color(red: 0.72, green: 0.74, blue: 0.80) : Color(red: 0.72, green: 0.60, blue: 0.40)
        ctx.fill(Path(ellipseIn: camera.rect(engine.baseX, engine.baseY, engine.homeRadius)),
                 with: .radialGradient(Gradient(stops: [.init(color: yard.opacity(0.75), location: 0),
                                                        .init(color: yard.opacity(0.6), location: 0.75),
                                                        .init(color: yard.opacity(0), location: 1)]),
                                       center: camera.point(engine.baseX, engine.baseY), startRadius: 0,
                                       endRadius: camera.len(engine.homeRadius)))
    }

    /// Dirt roads the enemies come down, from every entrance to the Base.
    private func paintRoads() {
        let dirt = Color(red: 0.72, green: 0.6, blue: 0.4)
        for side in engine.entrances {
            let d = side.direction, isX = d.x != 0
            let far = (isX ? Engine.homeHalfWidth : Engine.homeHalfHeight) + (engine.isOpen(side) ? (isX ? Engine.landDepthX : Engine.landDepthY) : 14)
            var road = Path()
            for k in 0...12 {
                let t = Double(k) / 12 * far, bend = sin(t * 0.05 + Double(side.rawValue)) * 4 * min(1, t / 40)
                let at = camera.point(engine.baseX + d.x * t + d.y * bend, engine.baseY + d.y * t + d.x * bend)
                if k == 0 { road.move(to: at) } else { road.addLine(to: at) }
            }
            ctx.stroke(road, with: .color(dirt.darker(0.15).opacity(0.5)), style: StrokeStyle(lineWidth: camera.len(13), lineJoin: .round))
            ctx.stroke(road, with: .color(dirt.opacity(0.85)), style: StrokeStyle(lineWidth: camera.len(10.5), lineJoin: .round))
        }
    }

    /// Whether anything that matters stands near a spot, or a road runs there.
    private func isTaken(_ x: Double, _ y: Double) -> Bool {
        let dx = abs(x - engine.baseX), dy = abs(y - engine.baseY)
        // The river through the meadow.
        if y > engine.home.maxY, abs(y - engine.area(.south).maxY + 16) < 11 { return true }
        return dx < 12 || dy < 12 || hypot(dx, dy) < 50 || engine.pads.contains { hypot($0.x - x, $0.y - y) < 13 }
    }

    /// What each Land looks like: nobody can bump into any of it. Flat things
    /// go here; the rest stands in depth order with everyone else.
    private func paintScenery() {
        guard !isIce, engine.isOpen(.south), visible(engine.baseX, engine.area(.south).maxY - 14, margin: 110) else { return }
        // The river through the meadow.
        let y = engine.area(.south).maxY - 16
        var river = Path()
        for k in 0...24 {
            let x = engine.home.minX + Double(k) / 24 * Engine.homeHalfWidth * 2
            let at = camera.point(x, y + sin(x * 0.07) * 4)
            if k == 0 { river.move(to: at) } else { river.addLine(to: at) }
        }
        ctx.stroke(river, with: .color(Color(red: 0.75, green: 0.7, blue: 0.5)), lineWidth: camera.len(10))
        ctx.stroke(river, with: .color(Color(red: 0.3, green: 0.6, blue: 0.85)), lineWidth: camera.len(8))
        ctx.stroke(river, with: .color(.white.opacity(0.35)), style: StrokeStyle(lineWidth: camera.len(0.5), dash: [camera.len(4), camera.len(7)], dashPhase: camera.len(-time * 4)))
        // A bridge where the road crosses.
        let bridge = camera.rect(engine.baseX, y + sin(engine.baseX * 0.07) * 4, 7.5, 6)
        ctx.sheen(Path(roundedRect: bridge, cornerRadius: camera.len(0.8)), in: bridge, Color(red: 0.6, green: 0.43, blue: 0.27), outline: Color(red: 0.33, green: 0.22, blue: 0.12), lineWidth: 1.5)
        for k in 1..<6 {
            ctx.fill(Path(CGRect(x: bridge.minX, y: bridge.minY + bridge.height * CGFloat(k) / 6, width: bridge.width, height: 1)), with: .color(.black.opacity(0.3)))
        }
    }

    private func paintProp(_ x: Double, _ y: Double, _ k: Double) {
        switch side(x, y) {
        case .east:
            for (dx, dy, r) in [(0.0, 0.0, 2.6 + k * 2), (3.0 + k, 1.0, 1.7), (-2.6, 1.0, 1.4)] {
                ctx.groundShadow(camera.rect(x + dx, y + dy + r * 0.5, r * 1.2, r * 0.45), opacity: 0.3)
                let at = camera.rect(x + dx, y + dy, r, r * 0.8)
                ctx.shaded(Path(ellipseIn: at), in: at, Color(red: 0.66, green: 0.55, blue: 0.43), outline: Color(red: 0.38, green: 0.3, blue: 0.22), lineWidth: 1)
            }
        case .west where k < 0.55:
            // A broken column.
            let h = 4 + k * 9
            ctx.groundShadow(camera.rect(x + 1, y + 0.4, 2.6, 1), opacity: 0.3)
            let shaft = CGRect(x: camera.point(x - 1.3, 0).x, y: camera.point(0, y - h).y, width: camera.len(2.6), height: camera.len(h))
            ctx.fill(Path(roundedRect: shaft, cornerRadius: camera.len(0.3)),
                     with: .linearGradient(Gradient(colors: [Color(white: 0.9), Color(white: 0.72), Color(white: 0.5)]), startPoint: CGPoint(x: shaft.minX, y: 0), endPoint: CGPoint(x: shaft.maxX, y: 0)))
            ctx.stroke(Path(roundedRect: shaft, cornerRadius: camera.len(0.3)), with: .color(Color(white: 0.35)), lineWidth: 1)
            let foot = camera.rect(x, y, 2, 0.7)
            ctx.sheen(Path(roundedRect: foot, cornerRadius: camera.len(0.2)), in: foot, Color(white: 0.75), outline: Color(white: 0.35), lineWidth: 1)
        case .south where k < 0.75, nil where k < 0.45 && !isCorner(x, y):
            // A bush with berries.
            ctx.groundShadow(camera.rect(x, y + 1, 3, 1), opacity: 0.25)
            for (dx, dy, r) in [(-1.5, 0.0, 1.7), (1.5, 0.1, 1.6), (0.0, -1.0, 2.0)] {
                let at = camera.rect(x + dx, y + dy - 0.5, r)
                ctx.shaded(Path(ellipseIn: at), in: at, Color(red: 0.3, green: 0.55, blue: 0.24), outline: Color(red: 0.16, green: 0.34, blue: 0.14), lineWidth: 0.8)
            }
            for (dx, dy) in [(-1.4, -0.8), (0.8, -1.6), (1.9, 0.0), (0.0, 0.2)] {
                ctx.fill(Path(ellipseIn: camera.rect(x + dx, y + dy, 0.35)), with: .color(k > 0.3 ? .red : .white))
            }
        default:
            paintTree(Engine.Tree(x: x, y: y, wood: 3 + Int(k * 5)), index: -1)
        }
    }

    /// Whether clouds still hide a spot: a closed Land, and a corner until
    /// both Lands beside it are open.
    private func isFoggy(_ x: Double, _ y: Double) -> Bool {
        // Held back a little, so the clouds' soft edge ends near the border.
        let h = engine.home, back = 9.0
        if y < h.minY - back, !engine.isOpen(.north) { return true }
        if y > h.maxY + back, !engine.isOpen(.south) { return true }
        if x < h.minX - back, !engine.isOpen(.west) { return true }
        return x > h.maxX + back && !engine.isOpen(.east)
    }

    /// Clouds over the Lands still to clear, drifting a little.
    private func paintFog() {
        guard !isIce else { return }
        let fog = Color(red: 0.8, green: 0.85, blue: 0.9), cell = 9.0
        let puff = Gradient(stops: [.init(color: fog.lighter(0.55), location: 0), .init(color: fog, location: 0.55), .init(color: fog.opacity(0), location: 1)])
        let minX = Int(((camera.originX - 14) / cell).rounded(.down)), maxX = Int((camera.originX + camera.viewW + 14) / cell)
        let minY = Int(((camera.originY - 14) / cell).rounded(.down)), maxY = Int((camera.originY + camera.viewH + 14) / cell)
        for row in minY...maxY {
            for column in minX...maxX {
                let k = Double(((column &* 73) ^ (row &* 151)) & 31) / 31
                let x = (Double(column) + (row.isMultiple(of: 2) ? 0.5 : 0) + k * 0.5) * cell, y = (Double(row) + (1 - k) * 0.5) * cell
                guard isFoggy(x, y) else { continue }
                let r = 11 + k * 4, dx = sin(time * 0.5 + k * 20) * 1.2
                ctx.fill(Path(ellipseIn: camera.rect(x + dx, y, r)),
                         with: .radialGradient(puff, center: camera.point(x + dx - 1, y - 2.5), startRadius: 0, endRadius: camera.len(r)))
            }
        }
    }

    private static let forest = Color(red: 0.16, green: 0.29, blue: 0.16)

    /// Softens the straight borders between home, the Lands and the forest.
    private func paintBorders() {
        let h = engine.home, c = Self.groundColor(nil), soft = 16.0
        for side in Engine.Side.allCases where engine.isOpen(side) {
            let a = engine.area(side), d = side.direction
            let from = camera.point(d.x > 0 ? a.minX : a.maxX, d.y > 0 ? a.minY : a.maxY)
            let to = CGPoint(x: from.x + camera.len(d.x * soft), y: from.y + camera.len(d.y * soft))
            let strip = d.x != 0 ? Engine.Area(minX: d.x > 0 ? a.minX : a.maxX - soft, minY: a.minY, maxX: d.x > 0 ? a.minX + soft : a.maxX, maxY: a.maxY)
                : Engine.Area(minX: a.minX, minY: d.y > 0 ? a.minY : a.maxY - soft, maxX: a.maxX, maxY: d.y > 0 ? a.minY + soft : a.maxY)
            ctx.fill(Path(rect(strip)), with: .linearGradient(Gradient(colors: [c, c.opacity(0)]), startPoint: from, endPoint: to))
        }
        // The forest's shade falls a little way out of the corners.
        let shade = Gradient(colors: [Self.forest, Self.forest.opacity(0)]), r = 14.0
        for side in Engine.Side.allCases where engine.isOpen(side) {
            let a = engine.area(side)
            let d = side.direction
            let outer = (d.x > 0 ? a.maxX - r : a.minX, d.y > 0 ? a.maxY - r : a.minY, d.x < 0 ? a.minX + r : a.maxX, d.y < 0 ? a.minY + r : a.maxY, -d.x, -d.y)
            let strips = [outer] + (side.direction.x != 0
                ? [(a.minX, a.minY, a.maxX, a.minY + r, 0.0, 1.0), (a.minX, a.maxY - r, a.maxX, a.maxY, 0.0, -1.0)]
                : [(a.minX, a.minY, a.minX + r, a.maxY, 1.0, 0.0), (a.maxX - r, a.minY, a.maxX, a.maxY, -1.0, 0.0)])
            for (x1, y1, x2, y2, dx, dy) in strips {
                let from = camera.point(dx < 0 ? x2 : x1, dy < 0 ? y2 : y1)
                ctx.fill(Path(rect(Engine.Area(minX: x1, minY: y1, maxX: x2, maxY: y2))),
                         with: .linearGradient(shade, startPoint: from, endPoint: CGPoint(x: from.x + camera.len(dx * r), y: from.y + camera.len(dy * r))))
            }
        }
        // Home's corners: shade once a Land beside them is open, and plain grass running under the fog until then.
        let corners: [(Double, Double, Engine.Side, Engine.Side)] = [
            (h.minX, h.minY, .west, .north), (h.maxX, h.minY, .east, .north), (h.minX, h.maxY, .west, .south), (h.maxX, h.maxY, .east, .south),
        ]
        for (x, y, a, b) in corners {
            guard engine.isOpen(a) || engine.isOpen(b) else {
                ctx.fill(Path(camera.rect(x, y, r)), with: .color(c))
                continue
            }
            ctx.fill(Path(ellipseIn: camera.rect(x, y, r)), with: .radialGradient(shade, center: camera.point(x, y), startRadius: 0, endRadius: camera.len(r)))
        }
    }

    private func paintFrost() {
        let frost = engine.level(.frost)
        guard frost > 0 else { return }
        let r = engine.frostRadius()
        let c = camera.point(engine.baseX, engine.baseY)
        let ring = Path(ellipseIn: camera.rect(engine.baseX, engine.baseY, r))
        ctx.fill(ring, with: .radialGradient(Gradient(colors: [.cyan.opacity(0), .cyan.opacity(0.06), .cyan.opacity(0.2)]),
                                             center: c, startRadius: 0, endRadius: camera.len(r)))
        ctx.stroke(ring, with: .color(.cyan.opacity(0.55)),
                   style: StrokeStyle(lineWidth: 1.5, dash: [5, 5], dashPhase: CGFloat(time * 10)))
    }

    // MARK: - Pads

    private func paintPads() {
        for pad in engine.pads where visible(pad.x, pad.y, margin: 10) && engine.isShown(pad) {
            let wait = engine.lockedUntil(pad), locked = wait != nil
            if Self.isBuilding(pad.upgrade), pad.level > 0 { continue } // Drawn standing, in depth order.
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
            let symbol = Self.padIcon(pad.upgrade, isIce)
            var icon = ctx.resolve(Image(systemName: locked ? "lock.fill" : symbol))
            icon.shading = .color(locked ? .gray : tint.darker(0.1))
            ctx.draw(icon, in: camera.rect(pad.x, pad.y - 0.8, 2.6))
            let caption = if let wait, pad.level == 0 { engine.variant.baseNames[min(wait, engine.variant.baseNames.count) - 1] }
                else if let side = pad.side { side.name }
                else if pad.upgrade == .base { engine.variant.baseNames[pad.level - 1] }
                else { HeroDefenseGame.name(pad.upgrade, isIce) + (pad.level > 0 ? " \(pad.level)" : "") }
            ctx.draw(Text(caption)
                .font(.system(size: camera.len(caption.count > 9 ? 1.35 : 1.8), weight: .bold, design: .rounded))
                .foregroundStyle(.black.opacity(0.75)), at: camera.point(pad.x, pad.y + 2.8))
            if pad.level == 0, locked { continue }
            priceTag(pad, price, at: pad.y - r - 2.2)
        }
    }

    /// What the next level costs, on a little sign: green when there's enough.
    private func priceTag(_ pad: Engine.Pad, _ price: Engine.Price?, at y: Double) {
        let text: String, back: Color
        if let price {
            let left = price.amount - pad.paid
            text = "\(left) \(price.resource.rawValue)"
            back = engine.banked(price.resource) >= left ? Color(red: 0.12, green: 0.5, blue: 0.22) : Color(red: 0.16, green: 0.17, blue: 0.22)
        } else if let wait = engine.lockedUntil(pad) {
            text = "Needs \(engine.variant.baseNames[wait - 1])"
            back = Color(red: 0.16, green: 0.17, blue: 0.22)
        } else {
            text = "MAX"
            back = Color(red: 0.7, green: 0.5, blue: 0.1)
        }
        let words = ctx.resolve(Text(text).font(.system(size: camera.len(2), weight: .heavy, design: .rounded)).foregroundStyle(.white))
        let size = words.measure(in: CGSize(width: 400, height: 100)), c = camera.point(pad.x, y)
        let box = CGRect(x: c.x - size.width / 2 - camera.len(1), y: c.y - size.height / 2 - 1, width: size.width + camera.len(2), height: size.height + 2)
        ctx.fill(Path(roundedRect: box, cornerRadius: box.height / 2), with: .color(back.opacity(0.88)))
        ctx.stroke(Path(roundedRect: box, cornerRadius: box.height / 2), with: .color(.white.opacity(0.35)), lineWidth: 1)
        ctx.draw(words, at: c)
    }

    /// Something built, standing on its Plot so the Hero can still upgrade it there.
    private func paintBuilt(_ pad: Engine.Pad, index: Int) {
        let wood = Color(red: 0.6, green: 0.4, blue: 0.22)
        let dark = Color(red: 0.36, green: 0.22, blue: 0.11)
        let flash = fx.flash(Watch.walls.rawValue, index)
        switch pad.upgrade {
        case .barricade:
            let broken = pad.hp <= 0
            let a = atan2(pad.y - engine.baseY, pad.x - engine.baseX) + .pi / 2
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
        default:
            let feet = camera.point(pad.x, pad.y + 2)
            var g = ctx
            g.translateBy(x: feet.x, y: feet.y)
            g.scaleBy(x: camera.scale, y: camera.scale)
            Buildings(ctx: g, time: time, tint: tint, isIce: isIce).paint(pad, isBusy: engine.variant == .bowRider || engine.isWorking(index))
        }
        // Close by, its level and what the next one costs.
        if engine.isHeroUp, hypot(pad.x - engine.heroX, pad.y - engine.heroY) < 20 {
            ctx.draw(Text("\(HeroDefenseGame.name(pad.upgrade, isIce)) \(pad.level)").font(.system(size: camera.len(1.8), weight: .heavy, design: .rounded))
                .foregroundStyle(.black.opacity(0.8)), at: camera.point(pad.x, pad.y + 4))
            priceTag(pad, engine.price(pad), at: pad.y - (pad.upgrade == .barricade ? 8.5 : 14))
        }
        if let price = engine.price(pad), pad.paid > 0 {
            let bar = camera.rect(pad.x, pad.y + 6, 5, 0.6)
            ctx.healthBar(bar, Double(pad.paid) / Double(price.amount), .yellow)
        }
        // Nobody there, or too cold to work.
        if isIce, [.tower, .sawmill, .hut].contains(pad.upgrade), !engine.isWorking(index) {
            var sign = ctx.resolve(Image(systemName: engine.isWarm(pad.x, pad.y) ? "person.fill.questionmark" : "snowflake"))
            sign.shading = .color(.white)
            let at = camera.rect(pad.x, pad.y - 11 + sin(time * 3) * 0.3, 1.7)
            ctx.fill(Path(ellipseIn: at.insetBy(dx: -camera.len(0.7), dy: -camera.len(0.7))), with: .color(Color(red: 0.2, green: 0.3, blue: 0.5)))
            ctx.draw(sign, in: at)
        }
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
                 with: .radialGradient(Gradient(stops: [.init(color: night.opacity(0), location: 0.55),
                                                        .init(color: night.opacity(0.55), location: 1)]),
                                       center: camera.point(engine.baseX, engine.baseY), startRadius: 0,
                                       endRadius: camera.len((engine.warmth + 14) * flicker)))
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
        let r = engine.baseRadius
        let flash = fx.flash(Watch.base.rawValue, 0)
        ctx.groundShadow(camera.rect(engine.baseX + 1, engine.baseY + 2, r * 1.15, r * 1.05), opacity: 0.35)
        if isIce {
            paintFurnace(r, flash)
        } else if engine.level(.base) < 3 {
            paintStockade(r, flash)
        } else {
            paintKeep(r, flash)
        }
        healthBar(engine.baseX, isIce ? engine.baseY - r - 9 : engine.baseY + r + 2.5, width: 16, engine.baseHP / engine.baseMaxHP, .orange)
    }

    /// Archers stand along the wall: more of them as they level up.
    private func paintArchers(_ r: Double, lift: Double) {
        let n = min(8, 1 + engine.level(.archers))
        let since = engine.pad(.archers)?.sinceShot ?? 9
        let posts = (0..<n).map { k -> (Double, Double) in
            let a = (Double(k) + 0.5) / Double(n) * 2 * .pi
            return (engine.baseX + cos(a) * r * 0.9, engine.baseY + sin(a) * r * 0.9)
        }
        for (x, y) in posts.sorted(by: { $0.1 < $1.1 }) {
            Sprites.person(ctx, .init(body: tint, head: .hood(tint.darker(0.3)), weapon: .bow), feet: camera.point(x, y - lift), h: camera.len(4),
                           pose: .init(facing: x < engine.baseX ? -1 : 1, attack: since < 0.2 ? 1 - since / 0.2 : 0), shadow: false)
        }
    }

    /// Bow Rider's first two Bases: tents inside a ring of stakes, then a
    /// taller ring with a wooden watchtower.
    private func paintStockade(_ r: Double, _ flash: Double) {
        let isOutpost = engine.level(.base) == 2
        let wood = Color(red: 0.62, green: 0.43, blue: 0.25).mix(with: .white, by: flash * 0.6)
        ctx.fill(Path(ellipseIn: camera.rect(engine.baseX, engine.baseY, r)), with: .color(Color(red: 0.74, green: 0.62, blue: 0.43)))
        func stakes(_ range: Range<Int>) {
            let n = 30, h = isOutpost ? 5.0 : 3.5
            for k in range {
                let a = Double(k) / Double(n) * 2 * .pi
                let f = camera.point(engine.baseX + cos(a) * r, engine.baseY + sin(a) * r), w = camera.len(0.95)
                var stake = Path()
                stake.addLines([CGPoint(x: f.x - w, y: f.y), CGPoint(x: f.x - w, y: f.y - camera.len(h)), CGPoint(x: f.x, y: f.y - camera.len(h + 1.2)),
                                CGPoint(x: f.x + w, y: f.y - camera.len(h)), CGPoint(x: f.x + w, y: f.y)])
                stake.closeSubpath()
                ctx.fill(stake, with: .linearGradient(Gradient(colors: [wood.lighter(0.2), wood, wood.darker(0.35)]), startPoint: CGPoint(x: f.x - w, y: 0), endPoint: CGPoint(x: f.x + w, y: 0)))
                ctx.stroke(stake, with: .color(wood.darker(0.6)), lineWidth: 0.8)
            }
        }
        stakes(15..<30) // The far side, behind what's inside.
        var g = ctx
        let c = camera.point(engine.baseX, engine.baseY)
        g.translateBy(x: c.x, y: c.y)
        g.scaleBy(x: camera.scale, y: camera.scale)
        let b = Buildings(ctx: g, time: time, tint: tint, isIce: false)
        b.tent(x: -4.2, y: 2.5, size: 3.4, tint)
        if isOutpost { b.woodTower(x: 2.4, y: 3, height: 9) } else { b.tent(x: 3.6, y: 1.5, size: 2.8, Color(red: 0.85, green: 0.75, blue: 0.55)) }
        paintFlag(top: isOutpost ? -15 : -10)
        paintArchers(r, lift: isOutpost ? 4 : 2.5)
        stakes(0..<15)
    }

    /// Bow Rider's stone Bases: a fort, then a castle with corner towers, then
    /// a citadel with a second ring and golden roofs.
    private func paintKeep(_ r: Double, _ flash: Double) {
        let stone = Color(red: 0.62, green: 0.62, blue: 0.66).mix(with: .white, by: flash * 0.6)
        let rect = camera.rect(engine.baseX, engine.baseY, r)
        let wall = Path(ellipseIn: rect)
        ctx.shaded(wall, in: rect, stone, outline: stone.darker(0.5), lineWidth: camera.len(0.5))
        // Courtyard.
        let yard = camera.rect(engine.baseX, engine.baseY, r * 0.74)
        ctx.fill(Path(ellipseIn: yard), with: .color(Color(red: 0.6, green: 0.55, blue: 0.45)))
        ctx.stroke(Path(ellipseIn: yard), with: .color(.black.opacity(0.25)), lineWidth: camera.len(0.4))
        // Stone joints on the wall.
        for k in 0..<24 {
            let a = Double(k) / 24 * 2 * .pi
            var j = Path()
            j.move(to: camera.point(engine.baseX + cos(a) * r * 0.76, engine.baseY + sin(a) * r * 0.76))
            j.addLine(to: camera.point(engine.baseX + cos(a) * r * 0.98, engine.baseY + sin(a) * r * 0.98))
            ctx.stroke(j, with: .color(stone.darker(0.35)), lineWidth: 0.8)
        }
        // Battlements: little blocks lit on top.
        for k in 0..<12 {
            let a = Double(k) / 12 * 2 * .pi
            let b = camera.rect(engine.baseX + cos(a) * r * 0.92, engine.baseY + sin(a) * r * 0.92, 1.1)
            ctx.sheen(Path(roundedRect: b, cornerRadius: camera.len(0.25)), in: b, stone.lighter(0.1), outline: stone.darker(0.5), lineWidth: 0.8)
        }
        turret(engine.baseX, engine.baseY + 3, height: 9 + Double(engine.level(.base) - 3) * 1.5, width: r * 0.28, stone, roof: engine.level(.base) == 5 ? Color(red: 0.95, green: 0.76, blue: 0.25) : tint)
        let tier = engine.level(.base), gold = Color(red: 0.95, green: 0.76, blue: 0.25)
        if tier == 5 {
            // The citadel's inner ring.
            let inner = camera.rect(engine.baseX, engine.baseY, r * 0.62)
            ctx.stroke(Path(ellipseIn: inner), with: .color(stone.darker(0.45)), lineWidth: camera.len(2.1))
            ctx.stroke(Path(ellipseIn: inner), with: .color(stone.lighter(0.12)), lineWidth: camera.len(1.5))
        }
        let tip = 3 - (9 + Double(tier - 3) * 1.5) - 2.1 * r * 0.28
        paintFlag(top: tip - 4.5, from: tip + 0.5)
        paintArchers(r, lift: 1)
        // Corner towers.
        if tier >= 4 {
            let n = tier == 5 ? 6 : 4
            let spots = (0..<n).map { k -> (Double, Double) in
                let a = (Double(k) + (n == 4 ? 0.5 : 0)) / Double(n) * 2 * .pi
                return (engine.baseX + cos(a) * r, engine.baseY + sin(a) * r)
            }
            for (x, y) in spots.sorted(by: { $0.1 < $1.1 }) { turret(x, y, height: 8, width: 2.6, stone, roof: tier == 5 ? gold : tint) }
        }
    }

    /// A round stone tower seen from the side, with a cone roof.
    private func turret(_ x: Double, _ y: Double, height: Double, width: Double, _ stone: Color, roof: Color) {
        let feet = camera.point(x, y), u = camera.scale, w = width * u, h = height * u
        ctx.groundShadow(CGRect(x: feet.x - w * 1.1, y: feet.y - w * 0.3, width: w * 2.4, height: w * 0.8), opacity: 0.35)
        let body = Path(roundedRect: CGRect(x: feet.x - w, y: feet.y - h, width: w * 2, height: h + w * 0.25), cornerRadius: w * 0.25)
        ctx.fill(body, with: .linearGradient(Gradient(colors: [stone.lighter(0.25), stone, stone.darker(0.35)]), startPoint: CGPoint(x: feet.x - w, y: 0), endPoint: CGPoint(x: feet.x + w, y: 0)))
        ctx.stroke(body, with: .color(stone.darker(0.55)), lineWidth: 1)
        ctx.fill(Path(roundedRect: CGRect(x: feet.x - w * 0.18, y: feet.y - h * 0.65, width: w * 0.36, height: w * 0.9), cornerRadius: w * 0.18), with: .color(Color(red: 0.2, green: 0.18, blue: 0.22)))
        var cone = Path()
        cone.addLines([CGPoint(x: feet.x - w * 1.3, y: feet.y - h), CGPoint(x: feet.x, y: feet.y - h - w * 2.1), CGPoint(x: feet.x + w * 1.3, y: feet.y - h)])
        cone.closeSubpath()
        ctx.fill(cone, with: .linearGradient(Gradient(colors: [roof.lighter(0.3), roof, roof.darker(0.35)]), startPoint: CGPoint(x: feet.x - w, y: 0), endPoint: CGPoint(x: feet.x + w, y: 0)))
        ctx.stroke(cone, with: .color(roof.darker(0.55)), lineWidth: 1)
    }

    /// Ice Survive's Base: a campfire that grows into a great furnace, with a
    /// chimney for every other level.
    private func paintFurnace(_ r: Double, _ flash: Double) {
        let level = engine.level(.base), heat = engine.heat
        let x = engine.baseX, y = engine.baseY, c = camera.point(x, y), u = camera.scale
        ctx.fill(Path(ellipseIn: camera.rect(x, y, r)), with: .color(Color(red: 0.5, green: 0.46, blue: 0.44)))
        let glow = (0.55 + 0.12 * sin(time * 11) + 0.08 * sin(time * 17)) * heat
        ctx.fill(Path(ellipseIn: camera.rect(x, y, r * 2)), with: .radialGradient(Gradient(colors: [.orange.opacity(glow), .orange.opacity(0)]), center: c, startRadius: 0, endRadius: camera.len(r * 2)))
        // A ring of stones round it.
        for k in 0..<18 {
            let a = Double(k) / 18 * 2 * .pi, at = camera.rect(x + cos(a) * r, y + sin(a) * r, 1.4, 1.15)
            ctx.shaded(Path(ellipseIn: at), in: at, Color(red: 0.62, green: 0.62, blue: 0.68).mix(with: .white, by: flash * 0.6), outline: Color(red: 0.3, green: 0.3, blue: 0.35), lineWidth: 0.8)
        }
        var g = ctx
        g.translateBy(x: c.x, y: c.y + 4 * u)
        g.scaleBy(x: u, y: u)
        let b = Buildings(ctx: g, time: time, tint: tint, isIce: true)
        if level == 1 {
            b.fire(x: 0, y: 0, size: 2.4 * heat)
        } else {
            let w = 3.4 + Double(level) * 0.55, h = 5 + Double(level) * 1.3
            let iron = Color(red: 0.34, green: 0.33, blue: 0.38).mix(with: .white, by: flash * 0.6), brick = Color(red: 0.66, green: 0.34, blue: 0.26).mix(with: .white, by: flash * 0.6)
            for k in 0..<max(1, level / 2) {
                let cx = Double(k) * 3 - Double(max(1, level / 2) - 1) * 1.5
                b.box(cx - 1, -h - 5, 2, 7, iron)
                b.box(cx - 1.4, -h - 5.6, 2.8, 1.2, iron.lighter(0.1))
                if Int(time * 60) % 14 == k * 4, heat > 0.5 {
                    fx.emit(.init(look: .smoke, x: x + cx, y: y + 4 - h - 6, vx: 2, vy: -6, gravity: 0, drag: 0.6, life: 1.6, size: 1.2, color: .white.opacity(0.7)))
                }
            }
            b.box(-w, -h, w * 2, h, level >= 4 ? iron : brick)
            for row in 1..<Int(h / 1.6) { b.line(-w + 0.3, -Double(row) * 1.6, w - 0.3, -Double(row) * 1.6, .black.opacity(0.22), 0.18) }
            b.box(-w - 0.6, -h - 0.9, w * 2 + 1.2, 1.5, iron.lighter(0.15))
            if level >= 5 { for dx in [-w + 1, w - 1] { b.dot(dx, -h + 1.3, 0.45, Color(red: 0.95, green: 0.76, blue: 0.25)) } }
            // The fire behind its door.
            b.arch(0, 0, 2.2 + Double(level) * 0.15, 4.2, Color(red: 0.15, green: 0.08, blue: 0.08))
            b.fire(x: 0, y: -0.3, size: (1.5 + Double(level) * 0.1) * max(0.35, heat))
        }
        if Int(time * 60) % 7 == 0, heat > 0.5 {
            fx.emit(.init(look: .dot, x: x + fx.random(-1...1), y: y + 2, vx: fx.random(-1.5...1.5), vy: -fx.random(5...9), gravity: 0, drag: 0.5, life: fx.random(0.6...1.1), size: fx.random(0.15...0.3), color: .orange))
        }
    }

    /// A pole with a flag that ripples in the wind.
    private func paintFlag(top: Double, from foot: Double = -1) {
        var pole = Path()
        pole.move(to: camera.point(engine.baseX, engine.baseY + foot))
        pole.addLine(to: camera.point(engine.baseX, engine.baseY + top))
        ctx.stroke(pole, with: .color(Color(red: 0.3, green: 0.22, blue: 0.15)), style: StrokeStyle(lineWidth: camera.len(0.35), lineCap: .round))
        var flag = Path()
        let steps = 8
        let len = 4.8, h = 2.6
        for k in 0...steps {
            let f = Double(k) / Double(steps)
            let wave = sin(time * 6 - f * 5) * 0.5 * f
            let pt = camera.point(engine.baseX + f * len, engine.baseY + top + wave + f * 0.4)
            if k == 0 { flag.move(to: pt) } else { flag.addLine(to: pt) }
        }
        for k in stride(from: steps, through: 0, by: -1) {
            let f = Double(k) / Double(steps)
            let wave = sin(time * 6 - f * 5) * 0.5 * f
            flag.addLine(to: camera.point(engine.baseX + f * len, engine.baseY + top + h + wave - f * 0.4))
        }
        flag.closeSubpath()
        let a = camera.point(engine.baseX, engine.baseY + top), b = camera.point(engine.baseX + len, engine.baseY + top)
        ctx.fill(flag, with: .linearGradient(Gradient(colors: [tint.darker(0.2), tint.lighter(0.15), tint.darker(0.1)]), startPoint: a, endPoint: b))
        ctx.stroke(flag, with: .color(tint.darker(0.5)), lineWidth: 0.8)
        ctx.fill(Path(ellipseIn: camera.rect(engine.baseX, engine.baseY + top, 0.45)), with: .color(Color(red: 0.95, green: 0.8, blue: 0.3)))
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
        case enemy(Engine.Enemy), hero, tree(Engine.Tree, Int), built(Engine.Pad, Int), survivor(Engine.Survivor), prop(Double, Double, Double)
    }

    private func paintStanding(isScene: Bool) {
        var all: [(Double, Standing)] = []
        for e in engine.enemies where visible(e.x, e.y, margin: 10) { all.append((e.y, .enemy(e))) }
        for (i, t) in engine.trees.enumerated() where visible(t.x, t.y, margin: 12) { all.append((t.y + 1.5, .tree(t, i))) }
        for (i, p) in engine.pads.enumerated() where Self.isBuilding(p.upgrade) && p.level > 0 && engine.isShown(p) && visible(p.x, p.y, margin: 14) {
            all.append((p.y, .built(p, i)))
        }
        for v in engine.survivors where visible(v.x, v.y, margin: 10) {
            // Whoever mans a Watchtower is up on it, once there.
            if let j = v.job, engine.pads[j].upgrade == .tower, engine.isWorking(j), hypot(v.x - engine.pads[j].x, v.y - engine.pads[j].y) < 8 { continue }
            all.append((v.y, .survivor(v)))
        }
        if !isIce {
            for (x, y, k) in spots(Self.props, margin: 14) where isCorner(x, y) || (!isTaken(x, y) && (side(x, y).map(engine.isOpen) ?? true)) { all.append((y + 1.5, .prop(x, y, k))) }
        }
        if engine.isHeroUp, !isScene { all.append((engine.heroY, .hero)) }
        all.sort { $0.0 < $1.0 }
        for (_, thing) in all {
            switch thing {
            case .enemy(let e): paintEnemy(e)
            case .hero: paintHero()
            case .tree(let t, let i): paintTree(t, index: i)
            case .built(let p, let i): paintBuilt(p, index: i)
            case .survivor(let v): paintSurvivor(v)
            case .prop(let x, let y, let k): paintProp(x, y, k)
            }
        }
    }

    /// Someone from the snow: shivering and waving, on the way, or at work.
    private func paintSurvivor(_ v: Engine.Survivor) {
        let coats = [Color(red: 0.75, green: 0.3, blue: 0.3), Color(red: 0.35, green: 0.5, blue: 0.3), Color(red: 0.8, green: 0.6, blue: 0.25), Color(red: 0.45, green: 0.35, blue: 0.6)]
        let coat = coats[abs(v.id) % 4], isLost = v.state == .lost, isWorking = v.job != nil && v.state == .home
        let shiver = isLost ? sin(time * 30) * 0.12 : 0
        Sprites.person(ctx, .init(body: coat, head: .furHat(coat.darker(0.35)), weapon: isWorking ? .ax : .none), feet: camera.point(v.x + shiver, v.y + 1.5), h: camera.len(5),
                       pose: .init(facing: v.x < engine.baseX ? 1 : -1, step: time * 10 + Double(v.id), moving: v.state == .following,
                                   attack: isWorking ? max(0, sin(time * 4 + Double(v.id))) : 0, chill: isLost ? 0.5 : 0))
        guard isLost else { return }
        let at = camera.rect(v.x, v.y - 7.5 + sin(time * 4) * 0.4, 2)
        ctx.fill(Path(ellipseIn: at), with: .color(.white))
        ctx.stroke(Path(ellipseIn: at), with: .color(coat), lineWidth: camera.len(0.4))
        ctx.draw(Text("!").font(.system(size: camera.len(3), weight: .black, design: .rounded)).foregroundStyle(coat), at: CGPoint(x: at.midX, y: at.midY))
    }

    /// Numbers floating up where something was earned.
    func paintPopups(_ popups: [(text: String, color: Color, x: Double, y: Double, at: Double)]) {
        for p in popups {
            let t = time - p.at
            guard t >= 0, t < 1, visible(p.x, p.y) else { continue }
            let at = camera.point(p.x, p.y - t * 5), font = Font.system(size: camera.len(2.8), weight: .black, design: .rounded)
            ctx.draw(Text(p.text).font(font).foregroundStyle(.black.opacity(0.6 * (1 - t))), at: CGPoint(x: at.x + 1, y: at.y + 1))
            ctx.draw(Text(p.text).font(font).foregroundStyle(p.color.opacity(1 - t * t)), at: at)
        }
    }

    /// Arrows at the edge of the screen: to survivors, the big enemy of the
    /// wave, and a Land there's enough gold for.
    func paintPointers(in size: CGSize, top: CGFloat) {
        var marks: [(Double, Double, String, Color)] = engine.survivors.filter { $0.state == .lost }.map { ($0.x, $0.y, "figure.wave", Color(red: 0.9, green: 0.45, blue: 0.2)) }
        marks += engine.enemies.filter { $0.kind == .warlord || $0.kind == .greatBear }.map { ($0.x, $0.y, "crown.fill", Color(red: 0.55, green: 0.15, blue: 0.6)) }
        if let land = engine.pads.filter({ p in p.upgrade == .land && engine.isShown(p) && (engine.price(p).map { engine.gold >= $0.amount - p.paid } ?? false) })
            .min(by: { hypot($0.x - engine.heroX, $0.y - engine.heroY) < hypot($1.x - engine.heroX, $1.y - engine.heroY) }) {
            marks.append((land.x, land.y, "map.fill", tint))
        }
        let frame = CGRect(x: 26, y: top + 50, width: size.width - 52, height: size.height - top - 110)
        for (x, y, symbol, color) in marks {
            let at = camera.point(x, y)
            guard !CGRect(origin: .zero, size: size).insetBy(dx: 8, dy: 8).contains(at) else { continue }
            let c = CGPoint(x: min(frame.maxX, max(frame.minX, at.x)), y: min(frame.maxY, max(frame.minY, at.y)))
            let a = atan2(at.y - c.y, at.x - c.x)
            var arrow = Path()
            arrow.addLines([CGPoint(x: c.x + cos(a) * 25, y: c.y + sin(a) * 25), CGPoint(x: c.x + cos(a + 0.6) * 15, y: c.y + sin(a + 0.6) * 15), CGPoint(x: c.x + cos(a - 0.6) * 15, y: c.y + sin(a - 0.6) * 15)])
            arrow.closeSubpath()
            ctx.fill(arrow, with: .color(color))
            let disc = CGRect(x: c.x - 16, y: c.y - 16, width: 32, height: 32)
            ctx.shaded(Path(ellipseIn: disc), in: disc, color, outline: .white, lineWidth: 2)
            var icon = ctx.resolve(Image(systemName: symbol))
            icon.shading = .color(.white)
            ctx.draw(icon, in: disc.insetBy(dx: 8, dy: 8))
        }
    }

    // MARK: - Enemies

    private func enemyColor(_ k: Engine.EnemyKind) -> Color {
        switch k {
        case .raider: Color(red: 0.80, green: 0.25, blue: 0.22)
        case .runner: Color(red: 0.95, green: 0.55, blue: 0.20)
        case .brute: Color(red: 0.50, green: 0.20, blue: 0.22)
        case .bowman: Color(red: 0.35, green: 0.42, blue: 0.25)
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
        let facing: Double = abs(m.dx) > 0.002 ? (m.dx > 0 ? 1 : -1) : (engine.baseX > e.x ? 1 : -1)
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
        case .bowman:
            pose.attack = moving ? 0 : max(0, 1 - e.cooldown)
            Sprites.person(ctx, .init(body: color, legs: Color(red: 0.25, green: 0.25, blue: 0.2), head: .hood(color.darker(0.35)), weapon: .bow),
                           feet: feet, h: camera.len(r * 2.6), pose: pose)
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
            case .bolt:
                trail(p.x, p.y, cx, cy, length: 10, width: 1.2, color: .yellow)
                shaft(p.x, p.y, cx, cy, length: 6, wood: Color(red: 0.35, green: 0.22, blue: 0.12), head: Color(white: 0.9), fletch: tint)
            case .enemyArrow:
                trail(p.x, p.y, cx, cy, length: 5, width: 0.8, color: .red)
                shaft(p.x, p.y, cx, cy, length: 3, wood: Color(red: 0.3, green: 0.1, blue: 0.1), head: Color(red: 0.9, green: 0.3, blue: 0.25), fletch: .red)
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

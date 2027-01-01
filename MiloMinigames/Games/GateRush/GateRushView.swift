import SwiftUI

struct GateRushView: View {
    typealias Engine = GateRushEngine

    @State private var game = GateRushGame()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let tint = Color(red: 0.14, green: 0.48, blue: 0.95)

    static let rules = """
        Lead a squad of shooters up an endless road. Drag anywhere to steer; the squad fires on its own.

        • Gates change your squad. Green ones add or multiply, red ones take away or divide.
        • Shooting a plus or minus gate raises its number, so a red one can turn green.
        • Shoot crates open for faster fire, more damage, a wider spread, a shield or more shooters.
        • Whatever reaches you takes shooters away. Chargers mark their lane in red, then rush down it.
        • Every few waves a boss comes. If it reaches you it takes half the squad, and at least 20 shooters. Beat it and two power gates follow: you can take one.

        The road speeds up as you go. You score for every meter and everything you shoot down, and the run ends when nobody is left.
        """

    var body: some View {
        RunScreen(session: game.session, title: "Gate Rush", tint: Self.tint, rules: Self.rules,
                  summary: { "Score \($0.score.formatted()) · Squad \($0.squad)" },
                  result: { ("Squad Lost", "\(plural($0.meters, "meter")) · \(plural($0.kills, "enemy", "enemies")) · \(plural($0.bosses, "boss", "bosses"))") },
                  backdrop: AnyView(RoadBackdrop()), isDarkScene: true,
                  onPlay: { game.session.play(Engine()) },
                  board: playing)
    }

    private func playing(_ engine: Engine) -> some View {
        GeometryReader { geo in
            let scale = min(geo.size.width / CGFloat(Engine.width + RoadPainter.verge * 2), geo.size.height / CGFloat(Engine.height))
            let insets = geo.safeAreaInsets
            road(engine, scale: scale, origin: CGPoint(x: (geo.size.width - CGFloat(Engine.width) * scale) / 2, y: insets.top))
                .frame(width: geo.size.width, height: geo.size.height + insets.top + insets.bottom)
                .offset(y: -insets.top)
        }
        .overlay(alignment: .top) { header(engine) }
        .sensoryFeedback(.impact(weight: .medium), trigger: game.hurt)
        .sensoryFeedback(.error, trigger: engine.isOver) { _, over in over }
    }

    private func header(_ engine: Engine) -> some View {
        VStack(spacing: 8) {
            RunHeader(score: engine.score, best: game.session.shownBest, stats: [("Meters", "\(engine.meters)")])
            HStack(spacing: 8) {
                level("bolt.fill", engine.fireRateLevel, Engine.maxFireRate, "Fire rate")
                level("flame.fill", engine.damageLevel, Engine.maxDamage, "Damage")
                level("arrow.left.and.right", engine.spreadLevel, Engine.maxSpread, "Spread")
                level("shield.fill", engine.shields, 3, "Shields")
            }
        }
        .padding(.horizontal, 16).padding(.top, 4)
        .allowsHitTesting(false)
    }

    /// An upgrade, with a bar that fills toward its most.
    private func level(_ icon: String, _ value: Int, _ most: Int, _ name: String) -> some View {
        HStack(spacing: 5) {
            Image(systemName: icon).font(.caption.bold()).foregroundStyle(value > 0 ? .yellow : .white.opacity(0.5))
            Capsule().fill(.white.opacity(0.2)).frame(height: 6)
                .overlay(alignment: .leading) {
                    GeometryReader { Capsule().fill(.yellow.gradient).frame(width: $0.size.width * min(1, CGFloat(value) / CGFloat(most))) }
                }
        }
        .padding(.horizontal, 9).padding(.vertical, 6)
        .background(.black.opacity(0.35), in: Capsule())
        .animation(.snappy, value: value)
        .accessibilityElement()
        .accessibilityLabel("\(name) \(value)")
    }

    // MARK: - Road

    private func road(_ engine: Engine, scale s: CGFloat, origin: CGPoint) -> some View {
        TimelineView(.animation(paused: game.session.isPaused)) { timeline in
            Canvas { ctx, size in
                game.fx.advance(to: timeline.date)
                RoadPainter(ctx: ctx, s: s, engine: engine, fx: game.fx, still: reduceMotion).paint(size, origin: origin)
            }
        }
        .overlay(alignment: .topLeading) {
            ForEach(game.popups) { popup in
                PopupLabel(popup: popup).position(x: origin.x + CGFloat(popup.x) * s, y: origin.y + CGFloat(popup.y) * s)
            }
        }
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 0).onChanged { game.dragChanged($0.translation, scale: s) }.onEnded { _ in game.dragEnded() })
        .accessibilityElement()
        .accessibilityLabel("Road")
        .accessibilityValue("Squad of \(engine.squad)")
        .accessibilityHint("Drag left or right to steer")
        .accessibilityAction(named: "Steer left") { game.nudge(-12) }
        .accessibilityAction(named: "Steer right") { game.nudge(12) }
    }

    static func rewardIcon(_ r: Engine.Reward) -> String {
        switch r {
        case .fireRate: "bolt.fill"
        case .damage: "flame.fill"
        case .spread: "arrow.left.and.right"
        case .shield: "shield.fill"
        case .recruits: "person.2.fill"
        }
    }
}

/// The empty road, behind the start screen.
private struct RoadBackdrop: View {
    var body: some View {
        Canvas { ctx, size in
            let s = size.width / CGFloat(GateRushEngine.width + RoadPainter.verge * 2)
            RoadPainter(ctx: ctx, s: s, engine: GateRushEngine(seed: 1), fx: GameFX(), still: true).paint(size, origin: CGPoint(x: RoadPainter.verge * s, y: 0), hasSquad: false)
        }
    }
}

/// The country a stretch of road runs through.
private enum Country: Int, CaseIterable {
    case meadow, desert, snow, city

    init(stretch: Int) { self = Self.allCases[stretch % Self.allCases.count] }

    var ground: Color {
        switch self {
        case .meadow: Color(red: 0.36, green: 0.62, blue: 0.3)
        case .desert: Color(red: 0.87, green: 0.68, blue: 0.42)
        case .snow: Color(red: 0.84, green: 0.9, blue: 0.97)
        case .city: Color(red: 0.16, green: 0.17, blue: 0.27)
        }
    }

    var road: Color {
        switch self {
        case .meadow: Color(red: 0.35, green: 0.37, blue: 0.41)
        case .desert: Color(red: 0.48, green: 0.4, blue: 0.34)
        case .snow: Color(red: 0.44, green: 0.5, blue: 0.6)
        case .city: Color(red: 0.2, green: 0.2, blue: 0.29)
        }
    }

    var curb: Color {
        switch self {
        case .meadow: Color(red: 0.85, green: 0.22, blue: 0.2)
        case .desert: Color(red: 0.85, green: 0.45, blue: 0.14)
        case .snow: Color(red: 0.2, green: 0.45, blue: 0.85)
        case .city: Color(red: 0.95, green: 0.72, blue: 0.1)
        }
    }
}

/// Draws one frame of the road. Split up so each part type-checks quickly.
private struct RoadPainter {
    typealias Engine = GateRushEngine
    let ctx: GraphicsContext
    let s: CGFloat
    let engine: Engine
    let fx: GameFX
    /// Reduce Motion: no shaking.
    let still: Bool
    /// Ground shown at least this wide on each side of the road.
    static let verge = 8.0

    private var time: Double { fx.time }

    func p(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: x * s, y: y * s) }
    func rect(_ x: Double, _ y: Double, _ hw: Double, _ hh: Double) -> CGRect {
        CGRect(x: (x - hw) * s, y: (y - hh) * s, width: hw * 2 * s, height: hh * 2 * s)
    }

    func paint(_ size: CGSize, origin: CGPoint, hasSquad: Bool = true) {
        watch()
        var world = ctx
        let shake = still ? .zero : fx.shakeOffset
        world.translateBy(x: origin.x + shake.width, y: origin.y + shake.height)
        // How far the picture reaches, in road units.
        let top = -Double(origin.y / s), bottom = top + Double(size.height / s), side = Double(origin.x / s)
        let painter = RoadPainter(ctx: world, s: s, engine: engine, fx: fx, still: still)
        painter.paintRoad(top: top, bottom: bottom, side: side)
        painter.paintLanes()
        painter.paintGates()
        painter.paintCrates()
        painter.paintEnemies()
        painter.paintBullets()
        if engine.squad > 0 && hasSquad { painter.paintSquad() }
        fx.draw(in: world, unit: s) { painter.p($0, $1) }
        // Things come out of the haze far ahead.
        let haze = Country(stretch: engine.stretch(at: 0)).ground.darker(0.65)
        let clear = origin.y + 42 * s
        ctx.fill(Path(CGRect(x: 0, y: 0, width: size.width, height: clear)),
                 with: .linearGradient(Gradient(stops: [.init(color: haze.opacity(0.95), location: 0), .init(color: haze.opacity(0.75), location: 0.6), .init(color: haze.opacity(0), location: 1)]),
                                       startPoint: .zero, endPoint: CGPoint(x: 0, y: clear)))
        painter.paintBossBar()
    }

    private func watch() {
        fx.track(0, engine.enemies.map {
            GameFX.Tracked(id: $0.id, x: $0.x, y: $0.y, hp: $0.hp, color: Self.enemyColor($0.kind), size: $0.kind.radius * 0.7)
        }, onGone: { t in
            fx.puff(t)
            if t.size > 8 { fx.shake(6, for: 0.45) } else if t.size > 4 { fx.shake(2, for: 0.15) }
        })
        fx.track(1, engine.crates.map {
            GameFX.Tracked(id: $0.id, x: $0.x, y: $0.y, hp: $0.hp, color: Color(red: 0.7, green: 0.48, blue: 0.25), size: Engine.Crate.halfSize)
        }, onHit: { t in
            fx.burst(t.x, t.y, color: t.color, count: 1, speed: 8...16, size: 0.4...0.7, life: 0.3...0.5, look: .chunk, gravity: 60, upward: 8)
        }, onGone: { t in
            fx.ring(t.x, t.y, radius: 9, color: .white, life: 0.35)
            fx.burst(t.x, t.y, color: t.color, count: 12, speed: 14...30, size: 0.6...1.2, life: 0.4...0.7, look: .chunk, gravity: 70, upward: 14)
            fx.burst(t.x, t.y, color: .yellow, count: 8, speed: 16...30, size: 0.3...0.5, life: 0.2...0.4, look: .spark)
        })
    }

    static func enemyColor(_ k: Engine.EnemyKind) -> Color {
        switch k {
        case .runner: Color(red: 0.90, green: 0.30, blue: 0.26)
        case .brute: Color(red: 0.62, green: 0.16, blue: 0.20)
        case .boss: Color(red: 0.48, green: 0.22, blue: 0.66)
        case .charger: Color(red: 0.95, green: 0.55, blue: 0.12)
        }
    }

    // MARK: - Road

    private static let grit: [(Double, Double, Double)] = {
        var g = SeededGenerator(seed: 5)
        return (0..<160).map { _ in
            (Double.random(in: 3..<97, using: &g), Double.random(in: 0..<Engine.height, using: &g), Double.random(in: 0..<1, using: &g))
        }
    }()

    /// A number from 0 to 1 that's always the same for the same place.
    private func chance(_ a: Int, _ b: Int) -> Double {
        let x = sin(Double(a) * 12.9898 + Double(b) * 78.233) * 43758.5453
        return x - x.rounded(.down)
    }

    /// The ground, the road with its grit, marks and curbs, and what stands
    /// beside it, all scrolling with the distance run.
    func paintRoad(top start: Double, bottom: Double, side: Double) {
        let scroll = engine.distance
        // A new stretch rolls in from the top while the old one leaves.
        let far = engine.stretch(at: start - 6), near = engine.stretch(at: bottom)
        let length = Engine.segmentGap * Double(Engine.segmentsPerBoss)
        for k in near...max(near, far) {
            let country = Country(stretch: k)
            let top = k == far ? start - 6 : scroll + 50 - length * Double(k + 1)
            let end = k == near ? bottom + 6 : scroll + 50 - length * Double(k)
            let ground = CGRect(x: -(side + 6) * s, y: top * s, width: (Engine.width + side * 2 + 12) * s, height: (end - top) * s)
            ctx.fill(Path(ground), with: .color(country.ground))
            ctx.fill(Path(CGRect(x: 0, y: top * s, width: Engine.width * s, height: (end - top) * s)),
                     with: .linearGradient(Gradient(colors: [country.road.darker(0.12), country.road.lighter(0.05), country.road.darker(0.12)]),
                                           startPoint: .zero, endPoint: p(Engine.width, 0)))
        }
        let wrapHeight = bottom - start + 12
        func wrap(_ y: Double) -> Double { (y / Engine.height * wrapHeight + scroll).truncatingRemainder(dividingBy: wrapHeight) + start - 6 }
        // Worn tracks down the lanes.
        for x in [20.0, 50.0, 80.0] {
            ctx.fill(Path(rect(x, (start + bottom) / 2, 6, (bottom - start) / 2 + 6)),
                     with: .linearGradient(Gradient(colors: [.clear, .black.opacity(0.09), .clear]), startPoint: p(x - 6, 0), endPoint: p(x + 6, 0)))
        }
        var light = Path(), dark = Path()
        for (x, y, k) in Self.grit {
            let r = rect(x, wrap(y), 0.25 + k * 0.25, 0.2 + k * 0.2)
            if k > 0.5 { light.addEllipse(in: r) } else { dark.addEllipse(in: r) }
        }
        ctx.fill(light, with: .color(.white.opacity(0.1)))
        ctx.fill(dark, with: .color(.black.opacity(0.16)))
        var dashes = Path()
        for y in stride(from: start - 24 + (scroll - start).truncatingRemainder(dividingBy: 24), to: bottom, by: 24) {
            for lane in [33.3, 66.6] { dashes.addRoundedRect(in: rect(lane, y + 5, 0.7, 5), cornerSize: CGSize(width: 0.5 * s, height: 0.5 * s)) }
        }
        ctx.fill(dashes, with: .color(.white.opacity(0.55)))
        // Curbs along both edges.
        let block = 6.0
        for (k, y) in stride(from: start - block * 2 + (scroll - start).truncatingRemainder(dividingBy: block * 2), to: bottom + block, by: block).enumerated() {
            let color = k.isMultiple(of: 2) ? Country(stretch: engine.stretch(at: y + block / 2)).curb : Color(white: 0.96)
            for x in [0.2, Engine.width - 0.2] {
                let r = rect(x, y + block / 2, 1.3, block / 2)
                ctx.fill(Path(r.offsetBy(dx: 0.5 * s, dy: 0)), with: .color(.black.opacity(0.22)))
                ctx.fill(Path(r), with: .color(color))
            }
        }
        // One thing beside the road every so often, far to near.
        let gap = 13.0
        let first = Int(((scroll - start + 12) / gap).rounded(.down)), last = Int(((scroll - bottom - 14) / gap).rounded(.up))
        for slot in stride(from: first, through: last, by: -1) {
            let y = scroll - Double(slot) * gap
            let country = Country(stretch: engine.stretch(at: y))
            for edge in [-1, 1] {
                let roll = chance(slot, edge)
                let x = Double(edge) * (Engine.width / 2 + 5.5 + chance(slot, edge + 7) * max(3, side - 5)) + Engine.width / 2
                thing(country, roll, x, y + chance(slot, edge + 3) * 7)
            }
        }
    }

    private func thing(_ country: Country, _ roll: Double, _ x: Double, _ y: Double) {
        let size = 0.8 + roll * 0.5
        func blob(_ dx: Double, _ dy: Double, _ r: Double, _ color: Color) {
            let b = rect(x + dx * size, y + dy * size, r * size, r * size)
            ctx.fill(Path(ellipseIn: b), with: .radialGradient(Gradient(colors: [color.lighter(0.3), color, color.darker(0.22)]),
                                                              center: CGPoint(x: b.minX + b.width * 0.35, y: b.minY + b.height * 0.3), startRadius: 0, endRadius: b.width * 0.75))
        }
        func bar(_ dx: Double, _ dy: Double, _ hw: Double, _ hh: Double, _ color: Color) {
            let r = rect(x + dx * size, y + dy * size, hw * size, hh * size)
            ctx.fill(Path(roundedRect: r, cornerRadius: min(r.width, r.height) * 0.45), with: .linearGradient(Gradient(colors: [color.lighter(0.15), color.darker(0.15)]), startPoint: r.origin, endPoint: CGPoint(x: r.maxX, y: r.minY)))
        }
        func shadow(_ r: Double) { ctx.groundShadow(rect(x + 1, y + 1.2, r * size, r * 0.5 * size), opacity: 0.3) }
        switch country {
        case .meadow:
            if roll < 0.45 {
                shadow(5)
                bar(0, -1.5, 0.9, 3, Color(red: 0.45, green: 0.3, blue: 0.18))
                let leaf = Color(red: 0.2, green: 0.5, blue: 0.22)
                blob(-2, -5, 3.4, leaf); blob(2.2, -5, 3.2, leaf); blob(0, -8, 3.8, leaf.lighter(0.08))
            } else {
                let petals: [Color] = [.yellow, .white, Color(red: 1, green: 0.5, blue: 0.65)]
                for k in 0..<5 {
                    let dx = chance(k, Int(roll * 999)) * 7 - 3.5, dy = chance(k + 9, Int(roll * 999)) * 7 - 3.5
                    ctx.fill(Path(ellipseIn: rect(x + dx, y + dy, 0.75, 0.75)), with: .color(petals[k % 3]))
                    ctx.fill(Path(ellipseIn: rect(x + dx, y + dy, 0.28, 0.28)), with: .color(.orange))
                }
            }
        case .desert:
            if roll < 0.5 {
                shadow(3.2)
                let green = Color(red: 0.3, green: 0.54, blue: 0.32)
                bar(0, -5, 1.3, 6, green); bar(-2.6, -5.5, 0.9, 2.2, green); bar(2.6, -7.5, 0.9, 2.2, green)
                bar(-1.5, -4, 1.6, 0.8, green); bar(1.5, -6, 1.6, 0.8, green)
            } else {
                shadow(4)
                let rock = Color(red: 0.72, green: 0.45, blue: 0.3)
                blob(0, -1, 3, rock); blob(2.6, 0, 1.8, rock)
            }
        case .snow:
            if roll < 0.6 {
                shadow(4)
                bar(0, -1, 0.8, 1.6, Color(red: 0.4, green: 0.28, blue: 0.2))
                for k in 0..<3 {
                    let w = (4.4 - Double(k) * 1.1) * size, base = y - (1.5 + Double(k) * 3.2) * size
                    var tree = Path()
                    tree.move(to: p(x - w, base)); tree.addLine(to: p(x, base - 5 * size)); tree.addLine(to: p(x + w, base)); tree.closeSubpath()
                    ctx.fill(tree, with: .color(Color(red: 0.16, green: 0.4, blue: 0.38)))
                    var cap = Path()
                    cap.move(to: p(x - w * 0.5, base - 2.5 * size)); cap.addLine(to: p(x, base - 5 * size)); cap.addLine(to: p(x + w * 0.5, base - 2.5 * size))
                    cap.addQuadCurve(to: p(x - w * 0.5, base - 2.5 * size), control: p(x, base - 1.3 * size))
                    ctx.fill(cap, with: .color(.white))
                }
            } else {
                blob(0, 0, 3.4, Color(red: 0.93, green: 0.96, blue: 1))
            }
        case .city:
            if roll < 0.5 {
                // A street lamp and its pool of light.
                ctx.fill(Path(ellipseIn: rect(x, y, 9, 6)), with: .radialGradient(Gradient(colors: [Color(red: 1, green: 0.85, blue: 0.5).opacity(0.45), .clear]),
                                                                                 center: p(x, y), startRadius: 0, endRadius: 9 * s))
                bar(0, -5, 0.5, 6, Color(white: 0.5))
                blob(0, -11, 1.5, Color(red: 1, green: 0.88, blue: 0.55))
            } else {
                // A rooftop with lit windows.
                let wall = Color(red: 0.27, green: 0.29, blue: 0.44)
                shadow(5)
                let r = rect(x, y - 5, 4.2, 6.5)
                ctx.fill(Path(r), with: .linearGradient(Gradient(colors: [wall.lighter(0.1), wall.darker(0.25)]), startPoint: r.origin, endPoint: CGPoint(x: r.minX, y: r.maxY)))
                for k in 0..<6 where chance(k, Int(roll * 999)) > 0.35 {
                    ctx.fill(Path(rect(x + (k.isMultiple(of: 2) ? -1.7 : 1.7), y - 9 + Double(k / 2) * 3.6, 0.9, 1.1)), with: .color(Color(red: 1, green: 0.85, blue: 0.45)))
                }
            }
        }
    }

    /// The lanes Chargers are about to rush down, striped in red.
    func paintLanes() {
        for e in engine.enemies where e.kind == .charger && e.y < Engine.chargeLine {
            let r = e.kind.radius, lane = rect(e.x, (e.y + Engine.squadY + 12) / 2, r, (Engine.squadY + 12 - e.y) / 2)
            var g = ctx
            g.clip(to: Path(lane))
            g.fill(Path(lane), with: .color(.red.opacity(0.16 + 0.08 * sin(time * 12))))
            var arrows = Path()
            for k in 0..<12 {
                let y = e.y + Double(k) * 14 + (time * 40).truncatingRemainder(dividingBy: 14)
                arrows.move(to: p(e.x - r * 0.7, y)); arrows.addLine(to: p(e.x, y + 4)); arrows.addLine(to: p(e.x + r * 0.7, y))
            }
            g.stroke(arrows, with: .color(.red.opacity(0.65)), style: StrokeStyle(lineWidth: 1.2 * s, lineCap: .round, lineJoin: .round))
        }
    }

    // MARK: - Gates

    /// Glowing panels of light between two posts, green for good and red for bad.
    func paintGates() {
        for g in engine.gates {
            let color: Color = g.prize != nil ? Color(red: 1, green: 0.76, blue: 0.15) : g.isGood ? Color(red: 0.2, green: 0.85, blue: 0.4) : Color(red: 0.95, green: 0.28, blue: 0.28)
            let fade = g.used ? 0.3 : 1.0
            let r = rect(g.x, g.y, g.halfWidth, 4)
            // Glow on the road.
            ctx.fill(Path(ellipseIn: rect(g.x, g.y + 3, g.halfWidth * 1.1, 4)),
                     with: .radialGradient(Gradient(colors: [color.opacity(0.35 * fade), .clear]), center: p(g.x, g.y + 3),
                                           startRadius: 0, endRadius: g.halfWidth * s))
            let panel = Path(roundedRect: r, cornerRadius: 3)
            ctx.fill(panel, with: .linearGradient(Gradient(colors: [color.opacity(0.65 * fade), color.opacity(0.3 * fade)]),
                                                  startPoint: CGPoint(x: r.midX, y: r.minY), endPoint: CGPoint(x: r.midX, y: r.maxY)))
            // Light bands drifting across.
            var g2 = ctx
            g2.clip(to: panel)
            for k in 0..<3 {
                let x = r.minX + ((time * 30 * s / 4 + Double(k) * r.width / 3).truncatingRemainder(dividingBy: r.width + 20)) - 10
                var band = Path()
                band.move(to: CGPoint(x: x, y: r.minY))
                band.addLine(to: CGPoint(x: x + 6, y: r.minY))
                band.addLine(to: CGPoint(x: x - 2, y: r.maxY))
                band.addLine(to: CGPoint(x: x - 8, y: r.maxY))
                band.closeSubpath()
                g2.fill(band, with: .color(.white.opacity(0.22 * fade)))
            }
            ctx.stroke(panel, with: .color(color.lighter(0.3).opacity(fade)), lineWidth: 2)
            // Posts.
            for side in [-1.0, 1.0] {
                let post = rect(g.x + side * g.halfWidth, g.y, 1.4, 5)
                ctx.sheen(Path(roundedRect: post, cornerRadius: 0.6 * s), in: post, Color(white: 0.75), outline: Color(white: 0.3), lineWidth: 1)
                ctx.fill(Path(ellipseIn: rect(g.x + side * g.halfWidth, g.y - 5, 1.2, 1.2)), with: .color(color.lighter(0.4).opacity(fade)))
            }
            if let prize = g.prize {
                var icon = ctx.resolve(Image(systemName: GateRushView.rewardIcon(prize)))
                icon.shading = .color(.white.opacity(fade))
                let fit = 5.5 / max(icon.size.width, icon.size.height)
                ctx.draw(icon, in: rect(g.x, g.y - 8, icon.size.width * fit / 2 * 1.6, icon.size.height * fit / 2 * 1.6))
                let name = Text(GateRushGame.rewardName(prize)).font(.system(size: 4.4 * s, weight: .black, design: .rounded))
                ctx.draw(name.foregroundStyle(.black.opacity(0.4 * fade)), at: CGPoint(x: p(g.x, g.y).x + 1, y: p(g.x, g.y).y + 1))
                ctx.draw(name.foregroundStyle(.white.opacity(fade)), at: p(g.x, g.y))
                continue
            }
            // A dot for every time shooting has raised it.
            for k in 0..<g.charge {
                ctx.fill(Path(ellipseIn: rect(g.x + (Double(k) - Double(Engine.maxCharge - 1) / 2) * 3, g.y + 6.5, 0.9, 0.9)), with: .color(.yellow.opacity(fade)))
            }
            let font = Font.system(size: 6.5 * s, weight: .black, design: .rounded)
            ctx.draw(Text(g.op.label).font(font).foregroundStyle(.black.opacity(0.35 * fade)), at: CGPoint(x: p(g.x, g.y).x + 1.5, y: p(g.x, g.y).y + 1.5))
            ctx.draw(Text(g.op.label).font(font).foregroundStyle(.white.opacity(fade)), at: p(g.x, g.y))
        }
    }

    // MARK: - Crates

    func paintCrates() {
        let wood = Color(red: 0.72, green: 0.5, blue: 0.27)
        let dark = Color(red: 0.42, green: 0.27, blue: 0.13)
        for c in engine.crates {
            let flash = fx.flash(1, c.id)
            let hs = Engine.Crate.halfSize
            ctx.groundShadow(rect(c.x + 0.8, c.y + hs * 0.9, hs * 1.1, 2), opacity: 0.4)
            let r = rect(c.x, c.y, hs, hs)
            let w = wood.mix(with: .white, by: flash * 0.7)
            ctx.sheen(Path(roundedRect: r, cornerRadius: 1.2 * s), in: r, w, outline: dark, lineWidth: s * 0.5)
            // Planks and a cross brace.
            var planks = Path()
            for k in 1..<3 {
                let y = r.minY + r.height * CGFloat(k) / 3
                planks.move(to: CGPoint(x: r.minX + s, y: y))
                planks.addLine(to: CGPoint(x: r.maxX - s, y: y))
            }
            ctx.stroke(planks, with: .color(dark.opacity(0.5)), lineWidth: s * 0.3)
            let inner = r.insetBy(dx: s * 0.9, dy: s * 0.9)
            ctx.stroke(Path(roundedRect: inner, cornerRadius: s), with: .color(w.darker(0.3)), lineWidth: s * 0.9)
            var brace = Path()
            brace.move(to: CGPoint(x: inner.minX, y: inner.maxY))
            brace.addLine(to: CGPoint(x: inner.maxX, y: inner.minY))
            ctx.stroke(brace, with: .color(w.darker(0.3)), lineWidth: s * 0.9)
            // Corner nails.
            for (nx, ny) in [(inner.minX, inner.minY), (inner.maxX, inner.minY), (inner.minX, inner.maxY), (inner.maxX, inner.maxY)] {
                ctx.fill(Path(ellipseIn: CGRect(x: nx - s * 0.3, y: ny - s * 0.3, width: s * 0.6, height: s * 0.6)), with: .color(Color(white: 0.85)))
            }
            // The reward, on a bright badge.
            let badge = rect(c.x, c.y - 1, 3.3, 3.3)
            let glow = 0.5 + 0.5 * sin(time * 5 + Double(c.id))
            ctx.fill(Path(ellipseIn: badge.insetBy(dx: -s * glow, dy: -s * glow)), with: .color(GateRushView.tint.opacity(0.25)))
            ctx.shaded(Path(ellipseIn: badge), in: badge, GateRushView.tint, outline: .white, lineWidth: s * 0.35)
            var icon = ctx.resolve(Image(systemName: GateRushView.rewardIcon(c.reward)))
            icon.shading = .color(.white)
            ctx.draw(icon, in: rect(c.x, c.y - 1, 2.1, 2.1))
            let hp = Text("\(Int(c.hp.rounded(.up)))").font(.system(size: 3.2 * s, weight: .heavy, design: .rounded).monospacedDigit())
            ctx.draw(hp.foregroundStyle(.black.opacity(0.5)), at: CGPoint(x: p(c.x, c.y + 4).x + 1, y: p(c.x, c.y + 4).y + 1))
            ctx.draw(hp.foregroundStyle(.white), at: p(c.x, c.y + 4))
        }
    }

    // MARK: - Enemies

    /// Enemies walk down the road toward the squad, seen from the front.
    func paintEnemies() {
        for e in engine.enemies {
            let r = e.kind.radius
            let flash = fx.flash(0, e.id)
            let tone = { (c: Color) in c.mix(with: .white, by: flash * 0.85) }
            let body = tone(Self.enemyColor(e.kind))
            let step = time * (e.kind == .runner ? 14 : e.kind == .brute ? 8 : e.kind == .charger ? (e.y < Engine.chargeLine ? 6 : 26) : 5) + Double(e.id)
            let bob = abs(sin(step)) * r * 0.08
            let ink = Color(red: 0.15, green: 0.08, blue: 0.12)
            ctx.groundShadow(rect(e.x, e.y + r * 0.85, r * 0.95, r * 0.28), opacity: 0.4)
            // Feet stepping.
            for side in [-1.0, 1.0] {
                let lift = max(0, sin(step + (side > 0 ? 0 : .pi))) * r * 0.15
                let foot = rect(e.x + side * r * 0.42, e.y + r * 0.78 - lift, r * 0.22, r * 0.14)
                ctx.fill(Path(ellipseIn: foot), with: .color(body.darker(0.4)))
            }
            // Arms out to the sides.
            for side in [-1.0, 1.0] {
                let swing = sin(step + (side > 0 ? .pi : 0)) * r * 0.12
                let arm = rect(e.x + side * r * 0.95, e.y + r * 0.1 + swing - bob, r * 0.2, r * 0.3)
                ctx.fill(Path(ellipseIn: arm), with: .color(body.darker(0.2)))
                ctx.stroke(Path(ellipseIn: arm), with: .color(ink.opacity(0.7)), lineWidth: max(1, s * 0.25))
            }
            // Horns.
            let hornColor = tone(e.kind == .boss ? Color(red: 1, green: 0.82, blue: 0.3) : Color(red: 0.95, green: 0.9, blue: 0.78))
            for side in [-1.0, 1.0] {
                var horn = Path()
                horn.move(to: p(e.x + side * r * 0.35, e.y - r * 0.6 - bob))
                horn.addQuadCurve(to: p(e.x + side * r * 0.8, e.y - r * 1.15 - bob), control: p(e.x + side * r * 0.75, e.y - r * 0.6 - bob))
                horn.addLine(to: p(e.x + side * r * 0.6, e.y - r * 0.55 - bob))
                horn.closeSubpath()
                ctx.fill(horn, with: .color(hornColor))
                ctx.stroke(horn, with: .color(ink.opacity(0.6)), lineWidth: max(0.8, s * 0.2))
            }
            // Body.
            let br = rect(e.x, e.y - bob, r, r * 0.92)
            ctx.shaded(Path(ellipseIn: br), in: br, body, outline: ink.opacity(0.8), lineWidth: max(1, s * 0.35))
            ctx.fill(Path(ellipseIn: rect(e.x, e.y + r * 0.35 - bob, r * 0.55, r * 0.35)), with: .color(body.lighter(0.25).opacity(0.6)))
            // Eyes: angry brows, glowing for the boss.
            let eyeY = e.y - r * 0.2 - bob
            for side in [-1.0, 1.0] {
                let er = rect(e.x + side * r * 0.32, eyeY, r * 0.2, r * 0.22)
                ctx.fill(Path(ellipseIn: er), with: .color(e.kind == .boss ? Color(red: 1, green: 0.95, blue: 0.5) : .white))
                ctx.fill(Path(ellipseIn: rect(e.x + side * r * 0.28, eyeY + r * 0.04, r * 0.09, r * 0.11)), with: .color(ink))
                var brow = Path()
                brow.move(to: p(e.x + side * r * 0.55, eyeY - r * 0.3))
                brow.addLine(to: p(e.x + side * r * 0.12, eyeY - r * 0.16))
                ctx.stroke(brow, with: .color(ink), style: StrokeStyle(lineWidth: max(1, r * 0.1 * s), lineCap: .round))
            }
            // Mouth with fangs.
            var mouth = Path()
            mouth.move(to: p(e.x - r * 0.3, e.y + r * 0.15 - bob))
            mouth.addQuadCurve(to: p(e.x + r * 0.3, e.y + r * 0.15 - bob), control: p(e.x, e.y + r * 0.42 - bob))
            mouth.closeSubpath()
            ctx.fill(mouth, with: .color(ink))
            for side in [-1.0, 1.0] {
                var fang = Path()
                fang.move(to: p(e.x + side * r * 0.2, e.y + r * 0.17 - bob))
                fang.addLine(to: p(e.x + side * r * 0.12, e.y + r * 0.32 - bob))
                fang.addLine(to: p(e.x + side * r * 0.06, e.y + r * 0.18 - bob))
                fang.closeSubpath()
                ctx.fill(fang, with: .color(.white))
            }
            if e.kind == .boss {
                var crown = ctx
                let top = p(e.x, e.y - r * 0.95 - bob)
                crown.translateBy(x: top.x, y: top.y)
                crown.scaleBy(x: r * s, y: r * s)
                Sprites.crown(crown, center: .zero, width: 0.7)
            }
            if e.kind != .runner {
                let label = Text("\(Int(e.hp.rounded(.up)))")
                    .font(.system(size: (e.kind == .boss ? 5 : 3.4) * s, weight: .heavy, design: .rounded).monospacedDigit())
                let at = p(e.x, e.y + r * 0.62 - bob)
                ctx.draw(label.foregroundStyle(.black.opacity(0.5)), at: CGPoint(x: at.x + 1, y: at.y + 1))
                ctx.draw(label.foregroundStyle(.white), at: at)
            }
        }
    }

    // MARK: - Bullets

    /// Glowing tracers with a fading streak behind.
    func paintBullets() {
        var glow = Path(), core = Path()
        for b in engine.bullets {
            let tail = p(b.x - b.dx * 0.04, b.y + 5)
            let head = p(b.x, b.y - 1.2)
            var streak = Path()
            streak.move(to: tail)
            streak.addLine(to: head)
            ctx.stroke(streak, with: .linearGradient(Gradient(colors: [Color.yellow.opacity(0), Color.yellow.opacity(0.6)]), startPoint: tail, endPoint: head),
                       style: StrokeStyle(lineWidth: 1.1 * s, lineCap: .round))
            glow.addEllipse(in: rect(b.x, b.y, 1.3, 2))
            core.addRoundedRect(in: rect(b.x, b.y, 0.45, 1.3), cornerSize: CGSize(width: 0.45 * s, height: 0.45 * s))
        }
        ctx.fill(glow, with: .color(Color.orange.opacity(0.35)))
        ctx.fill(core, with: .color(Color(red: 1, green: 0.97, blue: 0.75)))
    }

    // MARK: - Squad

    /// The squad: little helmeted shooters seen from behind, packed in a
    /// sunflower around the center, each stepping and firing in turn.
    func paintSquad() {
        let shown = min(engine.squad, 80)
        // A few shooters are drawn larger than many.
        let size = 1.25 + 0.75 / max(1, Double(shown) / 6)
        let spacing = engine.squadRadius / max(1, sqrt(Double(shown)))
        var spots: [(Double, Double, Int)] = []
        for k in 0..<shown {
            let a = Double(k) * 2.39996
            let d = spacing * sqrt(Double(k) + 0.5)
            spots.append((engine.squadX + cos(a) * d, Engine.squadY + sin(a) * d * 0.7, k))
        }
        spots.sort { $0.1 < $1.1 }
        // A team-colored ring on the road under the squad.
        let ringR = engine.squadRadius + 2
        ctx.fill(Path(ellipseIn: rect(engine.squadX, Engine.squadY + 1.5, ringR, ringR * 0.7)),
                 with: .radialGradient(Gradient(colors: [GateRushView.tint.opacity(0.3), GateRushView.tint.opacity(0)]),
                                       center: p(engine.squadX, Engine.squadY + 1.5), startRadius: 0, endRadius: ringR * s))
        let blue = Color(red: 0.25, green: 0.55, blue: 1)
        let ink = Color(red: 0.08, green: 0.12, blue: 0.25)
        var shadows = Path()
        for (x, y, _) in spots { shadows.addEllipse(in: rect(x, y + 1.6, 1.4, 0.5)) }
        ctx.fill(shadows, with: .color(.black.opacity(0.3)))
        let fire = engine.fireInterval
        for (x, y, k) in spots {
            // Drawn a little larger than their spacing, so they read as people.
            var g = ctx
            let c = p(x, y)
            g.translateBy(x: c.x, y: c.y)
            g.scaleBy(x: size, y: size)
            g.translateBy(x: -c.x, y: -c.y)
            let step = time * 12 + Double(k) * 0.9
            let bob = abs(sin(step)) * 0.25
            // Legs.
            for side in [-1.0, 1.0] {
                let lift = max(0, sin(step + (side > 0 ? 0 : .pi))) * 0.35
                g.fill(Path(roundedRect: rect(x + side * 0.45, y + 1.1 - lift / 2, 0.32, 0.55 - lift / 2), cornerRadius: 0.2 * s),
                         with: .color(Color(red: 0.2, green: 0.22, blue: 0.3)))
            }
            // Body and backpack.
            let body = rect(x, y - bob, 1.15, 1.05)
            g.shaded(Path(roundedRect: body, cornerRadius: 0.6 * s), in: body, blue, outline: ink, lineWidth: max(0.6, s * 0.18))
            g.fill(Path(roundedRect: rect(x, y + 0.1 - bob, 0.6, 0.55), cornerRadius: 0.2 * s), with: .color(blue.darker(0.35)))
            // Gun pointing up the road, with a flash when it fires.
            let gx = x + 0.75
            g.fill(Path(roundedRect: rect(gx, y - 1.4 - bob, 0.22, 0.9), cornerRadius: 0.1 * s), with: .color(Color(white: 0.2)))
            let beat = (time / fire + Double(k) * 0.37).truncatingRemainder(dividingBy: 1)
            if beat < 0.18 {
                let f = 1 - beat / 0.18
                g.fill(starPath(center: p(gx, y - 2.6 - bob), outer: 0.9 * s * f + 1, inner: 0.35 * s * f + 0.5, points: 4),
                         with: .color(Color(red: 1, green: 0.9, blue: 0.4).opacity(f)))
            }
            // Helmet from behind.
            let head = rect(x, y - 1.35 - bob, 0.85, 0.8)
            g.shaded(Path(ellipseIn: head), in: head, Color(red: 0.2, green: 0.38, blue: 0.75), outline: ink, lineWidth: max(0.6, s * 0.18))
            g.fill(Path(ellipseIn: rect(x - 0.25, y - 1.6 - bob, 0.25, 0.15)), with: .color(.white.opacity(0.6)))
        }
        if engine.shields > 0 {
            // A shimmering dome around the squad.
            let ry = engine.squadRadius * 0.7 + 3
            let dome = rect(engine.squadX, Engine.squadY, engine.squadRadius + 3, ry)
            ctx.fill(Path(ellipseIn: dome), with: .radialGradient(Gradient(colors: [Color.cyan.opacity(0), Color.cyan.opacity(0.12), Color.cyan.opacity(0.35)]),
                                                                  center: p(engine.squadX, Engine.squadY), startRadius: 0, endRadius: (engine.squadRadius + 3) * s))
            ctx.stroke(Path(ellipseIn: dome), with: .color(.cyan.opacity(0.85)), lineWidth: s * 0.6)
            ctx.stroke(Path(ellipseIn: dome), with: .color(.white.opacity(0.6)),
                       style: StrokeStyle(lineWidth: s * 0.4, dash: [s * 3, s * 5], dashPhase: CGFloat(time * 20)))
        }
        let label = Text("\(engine.squad)").font(.system(size: 5 * s, weight: .black, design: .rounded))
        let at = p(engine.squadX, Engine.squadY + engine.squadRadius * 0.7 + 5)
        ctx.fill(Path(roundedRect: CGRect(x: at.x - 6 * s, y: at.y - 3.2 * s, width: 12 * s, height: 6.4 * s), cornerRadius: 3.2 * s),
                 with: .color(.black.opacity(0.35)))
        ctx.draw(label.foregroundStyle(.white), at: at)
    }

    /// Boss health across the top.
    func paintBossBar() {
        if let boss = engine.boss {
            let bar = CGRect(x: 6 * s, y: 34 * s, width: (Engine.width - 12) * s, height: 2.8 * s)
            ctx.healthBar(bar, boss.hp / boss.maxHP, .purple)
        }
    }
}

/// A label that floats up and fades.
private struct PopupLabel: View {
    let popup: GateRushGame.Popup
    @State private var risen = false

    var body: some View {
        Text(popup.text)
            .font(.headline.weight(.heavy))
            .foregroundStyle(popup.good ? Color.green : Color.red)
            .shadow(color: .black.opacity(0.6), radius: 1)
            .offset(y: risen ? -30 : 0)
            .opacity(risen ? 0 : 1)
            .onAppear { withAnimation(.easeOut(duration: 0.9)) { risen = true } }
            .allowsHitTesting(false)
    }
}

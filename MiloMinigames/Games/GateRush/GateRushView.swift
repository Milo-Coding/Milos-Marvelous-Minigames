import SwiftUI

struct GateRushView: View {
    typealias Engine = GateRushEngine

    @State private var game = GateRushGame()
    @State private var confirmAbandon = false
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dismiss) private var dismiss

    static let tint = Color.blue

    var body: some View {
        Group {
            if let engine = game.engine {
                playing(engine)
            } else {
                PuzzleSetupView(
                    gameID: GateRushGame.gameID,
                    rules: "Lead a squad of shooters up an endless road. Drag anywhere to steer left and right; the squad fires on its own. Sliding gates add to, take from, multiply or divide your squad: aim for the green ones. Shoot crates open for upgrades: faster fire, more damage, wider spread, a shield or more shooters. Enemies that reach you take shooters away, and every few waves a boss comes: if it reaches you, it takes half your squad, and at least 20 shooters. The run ends when your squad is gone. Score is meters run plus points for what you shoot down. Harder difficulties scroll faster and have tougher enemies.\n\n" + bestScoresLine(GateRushGame.gameID),
                    savedSummary: game.pendingSave.map { "\($0.difficulty.title) · Score \($0.score) · Squad \($0.squad)" },
                    startNeedsConfirmation: game.newGameNeedsConfirmation,
                    onResume: game.resumeSave,
                    onStart: { game.abandon(); game.newGame($0) }
                )
            }
        }
        .navigationTitle("Gate Rush")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let engine = game.engine {
                if !engine.isOver && !game.isPaused {
                    Button("Pause", systemImage: "pause.fill") { withAnimation { game.pause() } }
                }
                Button("New Game") {
                    if game.newGameNeedsConfirmation {
                        game.pause()
                        confirmAbandon = true
                    } else {
                        game.abandon()
                    }
                }
            }
        }
        .confirmationDialog("Abandon current game?", isPresented: $confirmAbandon, titleVisibility: .visible) {
            Button("Abandon Game", role: .destructive) { game.abandon() }
        }
        .onAppear {
            game.loadSave()
            game.isOnScreen = scenePhase == .active
        }
        .onDisappear {
            game.isOnScreen = false
            game.persist()
        }
        .onChange(of: scenePhase) { _, phase in
            game.isOnScreen = phase == .active
            if phase != .active { game.pause() }
        }
    }

    private func playing(_ engine: Engine) -> some View {
        VStack(spacing: 10) {
            header(engine)
            upgrades(engine)
            GeometryReader { geo in
                let scale = min(geo.size.width / CGFloat(Engine.width), geo.size.height / CGFloat(Engine.height))
                road(engine, scale: scale)
                    .frame(width: CGFloat(Engine.width) * scale, height: CGFloat(Engine.height) * scale)
                    .frame(width: geo.size.width, height: geo.size.height)
            }
        }
        .padding()
        .sensoryFeedback(.impact(weight: .medium), trigger: game.hurt)
        .sensoryFeedback(.error, trigger: engine.isOver) { _, over in over }
        .overlay {
            if game.isPaused && !engine.isOver {
                pauseCard(engine)
            } else if engine.isOver {
                ScoreCardView(title: "Squad Lost", score: engine.score, best: game.shownBest,
                              isNewBest: game.isNewBest,
                              detail: "\(engine.meters) m · \(engine.kills) enemies · \(engine.bosses) bosses",
                              tint: Self.tint,
                              onPlayAgain: { game.newGame(engine.difficulty) },
                              onBack: { dismiss() })
                    .transition(.scale.combined(with: .opacity))
            }
        }
        .animation(.spring(duration: 0.35), value: engine.isOver)
    }

    private func header(_ engine: Engine) -> some View {
        HStack(alignment: .bottom) {
            stat("Score", "\(engine.score)", big: true)
            Spacer()
            stat("Squad", "\(engine.squad)")
            Spacer()
            stat("Meters", "\(engine.meters)")
            Spacer()
            stat("Best · \(engine.difficulty.title)", "\(game.shownBest)")
        }
        .accessibilityElement(children: .combine)
    }

    private func stat(_ label: String, _ value: String, big: Bool = false) -> some View {
        VStack(alignment: big ? .leading : .center) {
            Text(label).font(.caption).foregroundStyle(.secondary)
            Text(value)
                .font((big ? Font.title : .title3).bold().monospacedDigit())
                .contentTransition(.numericText())
        }
    }

    private func upgrades(_ engine: Engine) -> some View {
        HStack(spacing: 14) {
            level("bolt.fill", engine.fireRateLevel, "Fire rate")
            level("flame.fill", engine.damageLevel, "Damage")
            level("arrow.left.and.right", engine.spreadLevel, "Spread")
            level("shield.fill", engine.shields, "Shields")
            Spacer()
        }
        .font(.subheadline.bold().monospacedDigit())
    }

    private func level(_ icon: String, _ value: Int, _ name: String) -> some View {
        Label("\(value)", systemImage: icon)
            .foregroundStyle(value > 0 ? Self.tint : .secondary)
            .accessibilityLabel("\(name) \(value)")
    }

    // MARK: - Road

    private func road(_ engine: Engine, scale s: CGFloat) -> some View {
        roadCanvas(engine, scale: s)
            .overlay { popupLayer(scale: s) }
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .contentShape(Rectangle())
            .gesture(steering(scale: s))
            .accessibilityElement()
            .accessibilityLabel("Road")
            .accessibilityValue("Squad of \(engine.squad)")
            .accessibilityHint("Drag left or right to steer")
            .accessibilityAction(named: "Steer left") { game.nudge(-12) }
            .accessibilityAction(named: "Steer right") { game.nudge(12) }
    }

    private func roadCanvas(_ engine: Engine, scale s: CGFloat) -> some View {
        TimelineView(.animation(paused: game.isPaused)) { timeline in
            Canvas { ctx, size in
                game.fx.advance(to: timeline.date)
                RoadPainter(ctx: ctx, s: s, engine: engine, fx: game.fx).paint(size)
            }
        }
    }

    private func popupLayer(scale s: CGFloat) -> some View {
        ForEach(game.popups) { popup in
            PopupLabel(popup: popup)
                .position(x: CGFloat(popup.x) * s, y: CGFloat(popup.y) * s)
        }
    }

    private func steering(scale s: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { game.dragChanged($0.translation, scale: s) }
            .onEnded { _ in game.dragEnded() }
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

    // MARK: - Pause

    private func pauseCard(_ engine: Engine) -> some View {
        ZStack {
            Rectangle().fill(.background).ignoresSafeArea()
            VStack(spacing: 14) {
                Image(systemName: "pause.circle.fill").font(.system(size: 56)).foregroundStyle(Self.tint)
                Text("Paused").font(.largeTitle.bold())
                Text("\(engine.difficulty.title) · Score \(engine.score) · Squad \(engine.squad)")
                    .foregroundStyle(.secondary)
                Button("Resume") { withAnimation { game.resume() } }
                    .buttonStyle(.borderedProminent)
                    .tint(Self.tint)
                    .font(.headline)
                Button("Quit to Library") {
                    game.persist()
                    dismiss()
                }
            }
            .padding(32)
        }
        .transition(.opacity)
    }
}

/// Draws one frame of the road. Split up so each part type-checks quickly.
private struct RoadPainter {
    typealias Engine = GateRushEngine
    let ctx: GraphicsContext
    let s: CGFloat
    let engine: Engine
    let fx: GameFX

    private var time: Double { fx.time }

    func p(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: x * s, y: y * s) }
    func rect(_ x: Double, _ y: Double, _ hw: Double, _ hh: Double) -> CGRect {
        CGRect(x: (x - hw) * s, y: (y - hh) * s, width: hw * 2 * s, height: hh * 2 * s)
    }

    func paint(_ size: CGSize) {
        watch()
        var world = ctx
        let shake = fx.shakeOffset
        world.translateBy(x: shake.width, y: shake.height)
        let painter = RoadPainter(ctx: world, s: s, engine: engine, fx: fx)
        painter.paintRoad(size)
        painter.paintGates(size)
        painter.paintCrates(size)
        painter.paintEnemies(size)
        painter.paintBullets(size)
        painter.paintSquad(size)
        fx.draw(in: world, unit: s) { painter.p($0, $1) }
        paintBossBar(size)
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
        }
    }

    // MARK: - Road

    private static let grit: [(Double, Double, Double)] = {
        var g = SeededGenerator(seed: 5)
        return (0..<160).map { _ in
            (Double.random(in: 3..<97, using: &g), Double.random(in: 0..<Engine.height, using: &g), Double.random(in: 0..<1, using: &g))
        }
    }()

    /// Asphalt with grit, curbs, worn tire tracks and lane marks, all
    /// scrolling with the distance run.
    func paintRoad(_ size: CGSize) {
        let asphalt = Color(red: 0.31, green: 0.33, blue: 0.38)
        ctx.fill(Path(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: 10),
                 with: .linearGradient(Gradient(colors: [asphalt.darker(0.25), asphalt, asphalt.lighter(0.05)]),
                                       startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
        let scroll = engine.distance
        func wrap(_ y: Double) -> Double {
            let h = Engine.height + 10
            return ((y + scroll).truncatingRemainder(dividingBy: h) + h).truncatingRemainder(dividingBy: h) - 5
        }
        // Worn tracks down the lanes.
        for x in [20.0, 50.0, 80.0] {
            ctx.fill(Path(rect(x, Engine.height / 2, 6, Engine.height / 2)),
                     with: .linearGradient(Gradient(colors: [.clear, .black.opacity(0.08), .clear]),
                                           startPoint: p(x - 6, 0), endPoint: p(x + 6, 0)))
        }
        var light = Path(), dark = Path()
        for (x, y, k) in Self.grit {
            let r = rect(x, wrap(y), 0.25 + k * 0.25, 0.2 + k * 0.2)
            if k > 0.5 { light.addEllipse(in: r) } else { dark.addEllipse(in: r) }
        }
        ctx.fill(light, with: .color(.white.opacity(0.08)))
        ctx.fill(dark, with: .color(.black.opacity(0.15)))
        // Lane marks.
        let dash = 24.0
        let offset = engine.distance.truncatingRemainder(dividingBy: dash)
        for lane in [33.3, 66.6] {
            var y = offset - dash
            while y < Engine.height {
                ctx.fill(Path(roundedRect: rect(lane, y + 5, 0.7, 5), cornerRadius: 0.5 * s), with: .color(.white.opacity(0.5)))
                y += dash
            }
        }
        // Curbs in red and white along both edges.
        let block = 6.0
        let curbOffset = engine.distance.truncatingRemainder(dividingBy: block * 2)
        for x in [1.2, Engine.width - 1.2] {
            var y = curbOffset - block * 2
            var k = 0
            while y < Engine.height + block {
                let r = rect(x, y + block / 2, 1.2, block / 2)
                ctx.fill(Path(r), with: .color(k.isMultiple(of: 2) ? Color(red: 0.85, green: 0.22, blue: 0.2) : Color(white: 0.95)))
                y += block
                k += 1
            }
        }
        // A light vignette at the top, so things fade in from the distance.
        ctx.fill(Path(CGRect(x: 0, y: 0, width: size.width, height: size.height * 0.18)),
                 with: .linearGradient(Gradient(colors: [.black.opacity(0.35), .clear]), startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height * 0.18)))
    }

    // MARK: - Gates

    /// Glowing panels of light between two posts, green for good and red for bad.
    func paintGates(_ size: CGSize) {
        for g in engine.gates where !g.used || g.y < Engine.height {
            let good = g.op.isGood
            let color: Color = good ? Color(red: 0.2, green: 0.85, blue: 0.4) : Color(red: 0.95, green: 0.28, blue: 0.28)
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
            let font = Font.system(size: 6.5 * s, weight: .black, design: .rounded)
            ctx.draw(Text(g.op.label).font(font).foregroundStyle(.black.opacity(0.35 * fade)), at: CGPoint(x: p(g.x, g.y).x + 1.5, y: p(g.x, g.y).y + 1.5))
            ctx.draw(Text(g.op.label).font(font).foregroundStyle(.white.opacity(fade)), at: p(g.x, g.y))
        }
    }

    // MARK: - Crates

    func paintCrates(_ size: CGSize) {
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
    func paintEnemies(_ size: CGSize) {
        for e in engine.enemies {
            let r = e.kind.radius
            let flash = fx.flash(0, e.id)
            let tone = { (c: Color) in c.mix(with: .white, by: flash * 0.85) }
            let body = tone(Self.enemyColor(e.kind))
            let step = time * (e.kind == .runner ? 14 : e.kind == .brute ? 8 : 5) + Double(e.id)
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
    func paintBullets(_ size: CGSize) {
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
    func paintSquad(_ size: CGSize) {
        let shown = min(engine.squad, 80)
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
            g.scaleBy(x: 1.25, y: 1.25)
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
    func paintBossBar(_ size: CGSize) {
        if let boss = engine.boss {
            let bar = CGRect(x: 6 * s, y: 3 * s, width: (Engine.width - 12) * s, height: 2.4 * s)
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

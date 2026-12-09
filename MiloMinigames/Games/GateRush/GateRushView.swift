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
                    rules: "Lead a squad of shooters up an endless road. Drag anywhere to steer left and right; the squad fires on its own. Sliding gates add to, take from, multiply or divide your squad: aim for the green ones. Shoot crates open for upgrades: faster fire, more damage, wider spread, a shield or more shooters. Enemies that reach you take shooters away, and every few waves a boss comes. The run ends when your squad is gone. Score is meters run plus points for what you shoot down. Harder difficulties scroll faster and have tougher enemies.\n\n" + bestScoresLine(GateRushGame.gameID),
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
        Canvas { ctx, size in
            RoadPainter(ctx: ctx, s: s, engine: engine).paint(size)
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

    func p(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: x * s, y: y * s) }
    func rect(_ x: Double, _ y: Double, _ hw: Double, _ hh: Double) -> CGRect {
        CGRect(x: (x - hw) * s, y: (y - hh) * s, width: hw * 2 * s, height: hh * 2 * s)
    }

    func paint(_ size: CGSize) {
        paintRoad(size)
        paintGates(size)
        paintCrates(size)
        paintEnemies(size)
        paintBullets(size)
        paintSquad(size)
        paintBossBar(size)
    }

    /// Road and its scrolling lane marks.
    func paintRoad(_ size: CGSize) {
        ctx.fill(Path(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: 10),
                 with: .color(Color(red: 0.30, green: 0.33, blue: 0.38)))
        let dash = 24.0
        let offset = engine.distance.truncatingRemainder(dividingBy: dash)
        for lane in [33.3, 66.6] {
            var y = offset - dash
            while y < Engine.height {
                ctx.fill(Path(rect(lane, y + 5, 0.6, 5)), with: .color(.white.opacity(0.35)))
                y += dash
            }
        }
    }

    /// Gates.
    func paintGates(_ size: CGSize) {
        for g in engine.gates where !g.used || g.y < Engine.height {
            let good = g.op.isGood
            let color: Color = good ? .green : .red
            let r = rect(g.x, g.y, g.halfWidth, 4)
            ctx.fill(Path(roundedRect: r, cornerRadius: 3), with: .color(color.opacity(g.used ? 0.15 : 0.45)))
            ctx.stroke(Path(roundedRect: r, cornerRadius: 3), with: .color(color), lineWidth: 2)
            ctx.draw(Text(g.op.label).font(.system(size: 6 * s, weight: .heavy, design: .rounded))
                .foregroundStyle(.white), at: p(g.x, g.y))
        }
    }

    /// Crates.
    func paintCrates(_ size: CGSize) {
        for c in engine.crates {
            let r = rect(c.x, c.y, Engine.Crate.halfSize, Engine.Crate.halfSize)
            ctx.fill(Path(roundedRect: r, cornerRadius: 2 * s), with: .color(Color(red: 0.62, green: 0.42, blue: 0.22)))
            ctx.stroke(Path(roundedRect: r.insetBy(dx: s * 0.6, dy: s * 0.6), cornerRadius: 2 * s),
                       with: .color(Color(red: 0.42, green: 0.27, blue: 0.13)), lineWidth: s * 0.8)
            var icon = ctx.resolve(Image(systemName: GateRushView.rewardIcon(c.reward)))
            icon.shading = .color(.white)
            ctx.draw(icon, in: rect(c.x, c.y - 1.2, 3.2, 3.2))
            ctx.draw(Text("\(Int(c.hp.rounded(.up)))").font(.system(size: 3.2 * s, weight: .bold).monospacedDigit())
                .foregroundStyle(.white), at: p(c.x, c.y + 4))
        }
    }

    /// Enemies.
    func paintEnemies(_ size: CGSize) {
        for e in engine.enemies {
            let r = e.kind.radius
            let body: Color = switch e.kind {
            case .runner: Color(red: 0.90, green: 0.28, blue: 0.25)
            case .brute: Color(red: 0.62, green: 0.12, blue: 0.16)
            case .boss: Color(red: 0.45, green: 0.18, blue: 0.62)
            }
            let circle = Path(ellipseIn: rect(e.x, e.y, r, r))
            ctx.fill(circle, with: .color(body))
            ctx.stroke(circle, with: .color(.black.opacity(0.35)), lineWidth: s * 0.5)
            // Eyes, so they read as creatures.
            for side in [-1.0, 1.0] {
                ctx.fill(Path(ellipseIn: rect(e.x + side * r * 0.35, e.y - r * 0.15, r * 0.18, r * 0.18)), with: .color(.white))
            }
            if e.kind != .runner {
                ctx.draw(Text("\(Int(e.hp.rounded(.up)))")
                    .font(.system(size: (e.kind == .boss ? 5 : 3.4) * s, weight: .heavy).monospacedDigit())
                    .foregroundStyle(.white), at: p(e.x, e.y + r * 0.4))
            }
        }
    }

    /// Bullets.
    func paintBullets(_ size: CGSize) {
        for b in engine.bullets {
            ctx.fill(Path(roundedRect: rect(b.x, b.y, 0.6, 1.6), cornerRadius: 0.6 * s), with: .color(.yellow))
        }
    }

    /// The squad: shooters packed in a sunflower around the center.
    func paintSquad(_ size: CGSize) {
        let shown = min(engine.squad, 80)
        let spacing = engine.squadRadius / max(1, sqrt(Double(shown)))
        for k in 0..<shown {
            let a = Double(k) * 2.39996
            let d = spacing * sqrt(Double(k) + 0.5)
            let x = engine.squadX + cos(a) * d, y = Engine.squadY + sin(a) * d * 0.7
            let dot = Path(ellipseIn: rect(x, y, 1.5, 1.5))
            ctx.fill(dot, with: .color(Color(red: 0.25, green: 0.55, blue: 1)))
            ctx.stroke(dot, with: .color(.white), lineWidth: s * 0.35)
        }
        if engine.shields > 0 {
            let ring = Path(ellipseIn: rect(engine.squadX, Engine.squadY, engine.squadRadius + 3, engine.squadRadius * 0.7 + 3))
            ctx.stroke(ring, with: .color(.cyan.opacity(0.8)), lineWidth: s * 0.8)
        }
        ctx.draw(Text("\(engine.squad)").font(.system(size: 5 * s, weight: .heavy, design: .rounded))
            .foregroundStyle(.white), at: p(engine.squadX, Engine.squadY + engine.squadRadius * 0.7 + 5))
    }

    /// Boss health across the top.
    func paintBossBar(_ size: CGSize) {
        if let boss = engine.boss {
            let bar = CGRect(x: 6 * s, y: 3 * s, width: (Engine.width - 12) * s, height: 2.4 * s)
            ctx.fill(Path(roundedRect: bar, cornerRadius: s), with: .color(.black.opacity(0.4)))
            var fill = bar
            fill.size.width *= max(0, boss.hp / boss.maxHP)
            ctx.fill(Path(roundedRect: fill, cornerRadius: s), with: .color(.purple))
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

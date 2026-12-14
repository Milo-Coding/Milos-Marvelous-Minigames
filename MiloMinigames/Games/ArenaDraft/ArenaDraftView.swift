import SwiftUI

struct ArenaDraftView: View {
    typealias Engine = ArenaDraftEngine

    @State private var game = ArenaDraftGame()
    @State private var confirmAbandon = false
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dismiss) private var dismiss

    static let tint = Color.orange
    static let blue = Color(red: 0.25, green: 0.45, blue: 0.95)
    static let red = Color(red: 0.88, green: 0.25, blue: 0.25)

    var body: some View {
        Group {
            if let engine = game.engine {
                playing(engine)
            } else {
                PuzzleSetupView(
                    gameID: ArenaDraftGame.gameID,
                    rules: "Draft an army, then watch it fight. Before each Round you pick one of two cards, three times in the first Round and twice after, plus once more if you lost the last Round: a band of units, or an upgrade that makes a kind you have tougher or stronger. Your Rival drafts too; you can see its army, but not this Round's picks until the battle starts. Then the armies clash on their own. The side that's wiped out loses a heart; after 45 seconds, the side with more health left wins the Round. Armies carry over and grow from Round to Round. Take all three of your Rival's hearts to win the Match and face a stronger Rival. The run ends when you lose a Match; your score is Matches won.\n\nFootmen hold the line. Hounds are fast and come in packs. Archers shoot from the back. Shieldbearers are tough and block arrows. Bombers blow up crowds. Riders charge past the front to the archers and healers. Healers mend their allies. The Giant is huge and knocks foes back.\n\n" + bestScoresLine(ArenaDraftGame.gameID),
                    savedSummary: game.pendingSave.map(Self.summary),
                    startNeedsConfirmation: game.newGameNeedsConfirmation,
                    onResume: game.resumeSave,
                    onStart: { game.abandon(); game.newGame($0) }
                )
            }
        }
        .navigationTitle("Arena Draft")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let engine = game.engine {
                if engine.phase == .battle && !game.isPaused {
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

    static func summary(_ e: Engine) -> String {
        "\(e.difficulty.title) · \(e.matchesWon) won · Match \(e.match), Round \(e.round)"
    }

    private func playing(_ engine: Engine) -> some View {
        VStack(spacing: 10) {
            header(engine)
            GeometryReader { geo in
                let scale = min(geo.size.width / CGFloat(Engine.width), geo.size.height / CGFloat(Engine.height))
                arena(engine, scale: scale)
                    .frame(width: CGFloat(Engine.width) * scale, height: CGFloat(Engine.height) * scale)
                    .frame(width: geo.size.width, height: geo.size.height)
            }
            footer(engine)
        }
        .padding()
        .sensoryFeedback(.success, trigger: engine.lastResult) { _, r in r == .won }
        .sensoryFeedback(.impact(weight: .heavy), trigger: engine.lastResult) { _, r in r == .lost }
        .overlay {
            if game.isPaused && engine.phase == .battle {
                pauseCard(engine)
            } else if engine.isOver {
                ScoreCardView(title: "Run Over", score: engine.score, best: game.shownBest,
                              isNewBest: game.isNewBest,
                              detail: engine.score == 1 ? "1 Match won" : "\(engine.score) Matches won",
                              tint: Self.tint,
                              onPlayAgain: { game.newGame(engine.difficulty) },
                              onBack: { dismiss() })
                    .transition(.scale.combined(with: .opacity))
            }
        }
        .animation(.spring(duration: 0.35), value: engine.phase)
    }

    // MARK: - Header and footer

    private func header(_ engine: Engine) -> some View {
        VStack(spacing: 6) {
            HStack {
                side("You", hearts: engine.playerHearts, color: Self.blue, alignment: .leading)
                Spacer()
                VStack(spacing: 2) {
                    Text("Match \(engine.match)").font(.headline)
                    Text("Round \(engine.round)").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                side("Rival", hearts: engine.rivalHearts, color: Self.red, alignment: .trailing)
            }
            HStack {
                Text("Won \(engine.matchesWon)").font(.subheadline.bold().monospacedDigit())
                Spacer()
                Text("Best · \(engine.difficulty.title) \(game.shownBest)")
                    .font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func side(_ name: String, hearts: Int, color: Color, alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: 2) {
            Text(name).font(.headline).foregroundStyle(color)
            HStack(spacing: 3) {
                ForEach(0..<Engine.hearts, id: \.self) { i in
                    Image(systemName: i < hearts ? "heart.fill" : "heart")
                        .foregroundStyle(i < hearts ? Color.red : .secondary)
                }
            }
            .font(.title3)
            .accessibilityLabel("\(hearts) hearts")
        }
    }

    @ViewBuilder private func footer(_ engine: Engine) -> some View {
        HStack {
            switch engine.phase {
            case .drafting:
                Text("Pick \(engine.picksThisRound - engine.picksLeft + 1) of \(engine.picksThisRound)")
                    .font(.headline)
                Spacer()
                Text("Rival is drafting \(engine.rivalPicks.count)")
                    .font(.subheadline).foregroundStyle(.secondary)
            case .battle:
                if let b = engine.battle {
                    Text(b.time < 0 ? "Get ready" : "\(max(0, Int(Engine.roundLimit - b.time)))s left")
                        .font(.headline.monospacedDigit())
                }
                Spacer()
                Toggle(isOn: $game.isFast) { Label("2×", systemImage: "forward.fill") }
                    .toggleStyle(.button)
                    .tint(Self.tint)
            case .roundOver, .runOver:
                Spacer()
            }
        }
        .frame(height: 34)
    }

    // MARK: - Arena

    private func arena(_ engine: Engine, scale s: CGFloat) -> some View {
        TimelineView(.animation(paused: game.isPaused)) { timeline in
            Canvas { ctx, size in
                game.fx.advance(to: timeline.date)
                ArenaPainter(ctx: ctx, s: s, engine: engine, fx: game.fx).paint(size)
            }
        }
        .overlay { arenaOverlay(engine) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Arena")
    }

    @ViewBuilder private func arenaOverlay(_ engine: Engine) -> some View {
        switch engine.phase {
        case .drafting:
            HStack(spacing: 12) {
                ForEach(Array(engine.offer.enumerated()), id: \.offset) { i, card in
                    Button { withAnimation(.snappy) { game.pick(i) } } label: {
                        CardView(card: card)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 24)
            .transition(.scale.combined(with: .opacity))
        case .battle:
            if let b = engine.battle, b.time < 0 {
                banner("Round \(engine.round)")
            }
        case .roundOver:
            VStack(spacing: 14) {
                banner(roundTitle(engine))
                Button(engine.matchWon ? "Next Rival" : "Next Round") { withAnimation { game.proceed() } }
                    .buttonStyle(.borderedProminent)
                    .tint(Self.tint)
                    .font(.headline)
            }
        case .runOver:
            EmptyView()
        }
    }

    private func roundTitle(_ engine: Engine) -> String {
        if engine.matchWon { return "Match won!" }
        switch engine.lastResult {
        case .won: return "Round won!"
        case .lost: return "Round lost"
        default: return "Draw"
        }
    }

    private func banner(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 36, weight: .heavy, design: .rounded))
            .foregroundStyle(.white)
            .shadow(color: .black.opacity(0.5), radius: 3)
            .padding(.horizontal, 20).padding(.vertical, 8)
            .background(.black.opacity(0.25), in: Capsule())
            .allowsHitTesting(false)
    }

    // MARK: - Pause

    private func pauseCard(_ engine: Engine) -> some View {
        ZStack {
            Rectangle().fill(.background).ignoresSafeArea()
            VStack(spacing: 14) {
                Image(systemName: "pause.circle.fill").font(.system(size: 56)).foregroundStyle(Self.tint)
                Text("Paused").font(.largeTitle.bold())
                Text(Self.summary(engine)).foregroundStyle(.secondary)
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

    // MARK: - Symbols

    static func symbol(_ k: Engine.UnitKind) -> String {
        switch k {
        case .footman: "figure.fencing"
        case .hound: "pawprint.fill"
        case .archer: "arrow.up.right"
        case .shieldbearer: "shield.fill"
        case .bomber: "flame.fill"
        case .rider: "figure.equestrian.sports"
        case .healer: "cross.fill"
        case .giant: "figure.strengthtraining.traditional"
        }
    }
}

/// One draft card: the units it brings, or the upgrade it gives.
private struct CardView: View {
    typealias Engine = ArenaDraftEngine
    let card: Engine.Card

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                LinearGradient(colors: [Color(red: 1, green: 0.86, blue: 0.55), Color(red: 1, green: 0.7, blue: 0.35)],
                               startPoint: .top, endPoint: .bottom)
                art
            }
            .frame(height: 110)
            Text(title)
                .font(.headline.weight(.heavy))
                .multilineTextAlignment(.center)
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.35), radius: 1)
                .frame(maxWidth: .infinity, minHeight: 56)
                .padding(.horizontal, 6)
                .background(Color(red: 0.93, green: 0.5, blue: 0.25))
        }
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color(red: 0.75, green: 0.42, blue: 0.2), lineWidth: 3))
        .shadow(color: .black.opacity(0.25), radius: 6, y: 3)
        .frame(maxWidth: 160)
        .accessibilityElement()
        .accessibilityLabel(title)
        .accessibilityAddTraits(.isButton)
    }

    private var title: String {
        switch card {
        case .units(let k, let n): "+\(n) \(n == 1 && k == .giant ? "Giant" : k.name)"
        case .tougher(let k): "\(k.name)\nTougher"
        case .stronger(let k): "\(k.name)\nStronger"
        }
    }

    @ViewBuilder private var art: some View {
        switch card {
        case .units(let k, let n):
            let shown = min(n, 5)
            let size: CGFloat = k == .giant ? 54 : 30
            ZStack {
                ForEach(0..<shown, id: \.self) { i in
                    badge(k, size: size)
                        .offset(x: CGFloat(i - shown / 2) * size * 0.55, y: CGFloat(i % 2) * 10 - 5)
                }
            }
        case .tougher(let k), .stronger(let k):
            ZStack(alignment: .bottomTrailing) {
                badge(k, size: 52)
                Image(systemName: card == .tougher(k) ? "heart.fill" : "bolt.fill")
                    .font(.title2)
                    .foregroundStyle(card == .tougher(k) ? Color.red : Color.yellow)
                    .shadow(color: .black.opacity(0.4), radius: 1)
                    .offset(x: 10, y: 6)
            }
        }
    }

    private func badge(_ k: Engine.UnitKind, size: CGFloat) -> some View {
        Canvas { ctx, sz in
            let feet = CGPoint(x: sz.width / 2, y: sz.height * 0.92)
            ArenaPainter.drawUnit(ctx, k, side: .player, feet: feet, unit: size / (k == .giant ? 8 : 4.6),
                                  pose: .init(facing: 1), time: 0)
        }
        .frame(width: size * 1.4, height: size * 2.1)
        .shadow(color: .black.opacity(0.2), radius: 1, y: 1)
    }
}

/// Draws the arena: sand, the wooden rim, and the armies, lined up while
/// drafting or fighting in a battle.
private struct ArenaPainter {
    typealias Engine = ArenaDraftEngine
    let ctx: GraphicsContext
    let s: CGFloat
    let engine: Engine
    let fx: GameFX

    private var time: Double { fx.time }

    func p(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: CGFloat(x) * s, y: CGFloat(y) * s) }
    func circle(_ x: Double, _ y: Double, _ r: Double) -> CGRect {
        CGRect(x: CGFloat(x - r) * s, y: CGFloat(y - r) * s, width: CGFloat(r * 2) * s, height: CGFloat(r * 2) * s)
    }
    func oval(_ x: Double, _ y: Double, _ rx: Double, _ ry: Double) -> CGRect {
        CGRect(x: CGFloat(x - rx) * s, y: CGFloat(y - ry) * s, width: CGFloat(rx * 2) * s, height: CGFloat(ry * 2) * s)
    }

    func paint(_ size: CGSize) {
        let fighters = shownFighters()
        watch(fighters)
        var world = ctx
        let shake = fx.shakeOffset
        world.translateBy(x: shake.width, y: shake.height)
        let painter = ArenaPainter(ctx: world, s: s, engine: engine, fx: fx)
        painter.paintGround(size)
        if let b = engine.battle, engine.phase != .drafting {
            painter.paintBlastScorch(b)
        }
        painter.paintFighters(fighters)
        if let b = engine.battle, engine.phase != .drafting {
            painter.paintArrows(b)
            painter.paintBlasts(b)
        }
        fx.draw(in: world, unit: s) { painter.p($0, $1) }
    }

    func shownFighters() -> [Engine.Fighter] {
        if engine.phase == .drafting || engine.battle == nil {
            var id = 0
            return Engine.formation(engine.player, side: .player, firstID: &id)
                + Engine.formation(engine.rival, side: .rival, firstID: &id)
        }
        return engine.battle!.fighters
    }

    /// Hit flashes and death puffs while a battle is on; nothing is tracked
    /// while drafting, so armies lining up don't read as deaths.
    private func watch(_ fighters: [Engine.Fighter]) {
        guard let b = engine.battle, engine.phase != .drafting else {
            fx.begin("draft \(engine.match) \(engine.round)")
            return
        }
        fx.begin("battle \(engine.match) \(engine.round)")
        fx.track(0, fighters.map {
            let r = $0.kind.stats.radius
            return GameFX.Tracked(id: $0.id, x: $0.x, y: $0.y - r * 0.6, hp: $0.hp, color: Self.team($0.side), size: r * 0.7)
        })
        fx.track(1, b.blasts.map {
            GameFX.Tracked(id: Int($0.x * 1000) &* 31 &+ Int($0.y * 1000), x: $0.x, y: $0.y, hp: 1, color: .orange, size: $0.radius)
        }, onGone: { _ in }, onNew: { t in
            let big = t.size > 7
            fx.ring(t.x, t.y, radius: t.size * 1.2, color: .white, life: 0.35)
            fx.burst(t.x, t.y, color: Color(red: 1, green: 0.75, blue: 0.3), count: big ? 14 : 8, speed: t.size * 2...t.size * 5,
                     size: 0.3...0.6, life: 0.2...0.45, look: .spark, drag: 4)
            fx.burst(t.x, t.y, color: Color(white: 0.45), count: big ? 9 : 5, speed: t.size * 0.5...t.size * 1.5,
                     size: t.size * 0.18...t.size * 0.3, life: 0.5...0.9, look: .smoke, drag: 3, upward: 3)
            fx.burst(t.x, t.y, color: Color(red: 0.75, green: 0.62, blue: 0.42), count: 6, speed: 10...22, size: 0.3...0.5,
                     life: 0.35...0.6, look: .chunk, gravity: 60, upward: 12)
            fx.shake(big ? 4 : 2.5, for: big ? 0.3 : 0.2)
        })
    }

    static func team(_ side: Engine.Side) -> Color { side == .player ? ArenaDraftView.blue : ArenaDraftView.red }

    // MARK: - Ground

    private static let pebbles: [(Double, Double, Double)] = {
        var g = SeededGenerator(seed: 11)
        return (0..<90).map { _ in
            (Double.random(in: 6..<(Engine.width - 6), using: &g), Double.random(in: 6..<(Engine.height - 6), using: &g),
             Double.random(in: 0..<1, using: &g))
        }
    }()

    func paintGround(_ size: CGSize) {
        let full = CGRect(origin: .zero, size: size)
        let sand = Color(red: 0.93, green: 0.84, blue: 0.64)
        let center = p(Engine.width / 2, Engine.height / 2)
        ctx.fill(Path(roundedRect: full, cornerRadius: 12),
                 with: .radialGradient(Gradient(colors: [sand.lighter(0.25), sand, sand.darker(0.12)]), center: center,
                                       startRadius: 0, endRadius: max(size.width, size.height) * 0.65))
        // Each side's half is faintly tinted in its color.
        for (side, top) in [(Engine.Side.rival, true), (.player, false)] {
            let half = CGRect(x: 0, y: top ? 0 : size.height / 2, width: size.width, height: size.height / 2)
            let edge = CGPoint(x: size.width / 2, y: top ? 0 : size.height)
            ctx.fill(Path(half), with: .linearGradient(Gradient(colors: [Self.team(side).opacity(0.13), Self.team(side).opacity(0)]),
                                                       startPoint: edge, endPoint: CGPoint(x: size.width / 2, y: size.height / 2)))
        }
        // Raked arcs in the sand.
        var rake = Path()
        for k in 2...8 {
            let r = CGFloat(k) * 10 * s
            rake.addEllipse(in: CGRect(x: center.x - r, y: center.y - r * 0.9, width: r * 2, height: r * 1.8))
        }
        ctx.stroke(rake, with: .color(sand.darker(0.1).opacity(0.2)), lineWidth: max(1, s * 0.25))
        // Pebbles and footprints.
        for (x, y, k) in Self.pebbles {
            if k < 0.6 {
                let r = oval(x, y, 0.35 + k * 0.4, 0.25 + k * 0.3)
                ctx.shaded(Path(ellipseIn: r), in: r, Color(red: 0.72, green: 0.64, blue: 0.52))
            } else {
                ctx.fill(Path(ellipseIn: oval(x, y, 0.45, 0.8)), with: .color(sand.darker(0.15).opacity(0.5)))
            }
        }
        // The center ring and the halfway line.
        let ring = oval(Engine.width / 2, Engine.height / 2, 12, 10)
        ctx.stroke(Path(ellipseIn: ring), with: .color(.white.opacity(0.45)), lineWidth: max(1.5, s * 0.5))
        var mid = Path()
        mid.move(to: p(6, Engine.height / 2))
        mid.addLine(to: p(Engine.width - 6, Engine.height / 2))
        ctx.stroke(mid, with: .color(.white.opacity(0.45)), style: StrokeStyle(lineWidth: max(1.5, s * 0.5), dash: [8, 6]))

        // The wooden rim: planks with a dark inner shadow.
        ctx.stroke(Path(roundedRect: full.insetBy(dx: 10, dy: 10), cornerRadius: 8), with: .color(.black.opacity(0.12)), lineWidth: 8)
        let wood = Color(red: 0.58, green: 0.36, blue: 0.2)
        ctx.stroke(Path(roundedRect: full.insetBy(dx: 4, dy: 4), cornerRadius: 11),
                   with: .linearGradient(Gradient(colors: [wood.lighter(0.15), wood, wood.darker(0.2)]),
                                         startPoint: .zero, endPoint: CGPoint(x: size.width, y: size.height)), lineWidth: 8)
        var seams = Path()
        var x: CGFloat = 18
        while x < size.width - 10 {
            seams.move(to: CGPoint(x: x, y: 0)); seams.addLine(to: CGPoint(x: x, y: 8))
            seams.move(to: CGPoint(x: x, y: size.height)); seams.addLine(to: CGPoint(x: x, y: size.height - 8))
            x += 26
        }
        var y: CGFloat = 18
        while y < size.height - 10 {
            seams.move(to: CGPoint(x: 0, y: y)); seams.addLine(to: CGPoint(x: 8, y: y))
            seams.move(to: CGPoint(x: size.width, y: y)); seams.addLine(to: CGPoint(x: size.width - 8, y: y))
            y += 26
        }
        ctx.stroke(seams, with: .color(wood.darker(0.45)), lineWidth: 1)
        ctx.stroke(Path(roundedRect: full.insetBy(dx: 8.5, dy: 8.5), cornerRadius: 8),
                   with: .color(Color(red: 0.85, green: 0.6, blue: 0.35)), lineWidth: 1.5)
        // Torches in the corners, flickering.
        for (cx, cy) in [(0.0, 0.0), (1.0, 0.0), (0.0, 1.0), (1.0, 1.0)] {
            let c = CGPoint(x: 12 + (size.width - 24) * cx, y: 12 + (size.height - 24) * cy)
            let f = 0.8 + 0.2 * sin(time * 13 + cx * 5 + cy * 3)
            ctx.fill(Path(ellipseIn: CGRect(x: c.x - 26, y: c.y - 26, width: 52, height: 52)),
                     with: .radialGradient(Gradient(colors: [Color.orange.opacity(0.45 * f), .clear]), center: c, startRadius: 0, endRadius: 26))
            ctx.fill(Path(ellipseIn: CGRect(x: c.x - 4, y: c.y - 4, width: 8, height: 8)), with: .color(Color(red: 0.3, green: 0.2, blue: 0.12)))
            ctx.fill(Path(ellipseIn: CGRect(x: c.x - 3 * f, y: c.y - 3 * f, width: 6 * f, height: 6 * f)), with: .color(.yellow))
        }
    }

    // MARK: - Fighters

    func paintFighters(_ fighters: [Engine.Fighter]) {
        let battling = engine.phase != .drafting && engine.battle != nil
        for f in fighters.sorted(by: { $0.y < $1.y }) {
            let r = f.kind.stats.radius
            let m = battling ? fx.motion(0, f.id) : (0, 0)
            let moving = hypot(m.0, m.1) > 0.01
            let facing: Double = abs(m.0) > 0.004 ? (m.0 > 0 ? 1 : -1) : (f.side == .player ? 1 : -1)
            let interval = f.kind.stats.interval
            let since = interval - f.cooldown
            let attack = battling && interval > 0 && since >= 0 && since < 0.25 ? sin(since / 0.25 * .pi) : 0
            let pose = Sprites.Pose(facing: facing, step: time * (moving ? 10 + f.kind.stats.speed * 0.4 : 2) + Double(f.id) * 1.3,
                                    moving: moving, attack: attack, flash: battling ? fx.flash(0, f.id) : 0)
            // A ring in the team's color under each fighter.
            ctx.fill(Path(ellipseIn: oval(f.x, f.y + r * 0.6, r * 1.05, r * 0.4)), with: .color(Self.team(f.side).opacity(0.25)))
            ctx.stroke(Path(ellipseIn: oval(f.x, f.y + r * 0.6, r * 1.05, r * 0.4)), with: .color(Self.team(f.side).opacity(0.8)),
                       lineWidth: max(1, s * 0.3))
            Self.drawUnit(ctx, f.kind, side: f.side, feet: p(f.x, f.y + r * 0.6), unit: s * 1.2, pose: pose, time: time)
            if f.kind == .bomber, battling, Int(time * 60 + Double(f.id)) % 6 == 0 {
                let dir = facing
                fx.emit(.init(look: .spark, x: f.x + dir * r * 0.9, y: f.y - r * 1.2, vx: fx.random(-6...6), vy: fx.random(-10 ... -4),
                              gravity: 20, drag: 2, life: 0.25, size: 0.25, color: .yellow))
            }
            if f.hp < f.maxHP {
                let w = max(4, r * 2)
                ctx.healthBar(oval(f.x, f.y - r * 2.6 - 0.8, w / 2, 0.4), f.hp / f.maxHP, f.side == .player ? .green : .orange)
            }
        }
    }

    /// One unit as a little figure in its side's colors, feet at `feet`.
    /// `unit` is points per arena unit.
    static func drawUnit(_ ctx: GraphicsContext, _ k: Engine.UnitKind, side: Engine.Side, feet: CGPoint, unit s: CGFloat,
                         pose: Sprites.Pose, time: Double) {
        let team = team(side)
        let r = k.stats.radius
        let steel = Color(red: 0.72, green: 0.75, blue: 0.8)
        let gold = Color(red: 0.95, green: 0.78, blue: 0.3)
        switch k {
        case .footman:
            Sprites.person(ctx, .init(body: team, head: .helmet(steel), weapon: .sword, shield: team.darker(0.2)),
                           feet: feet, h: s * r * 2.9, pose: pose)
        case .hound:
            Sprites.animal(ctx, .init(kind: .hound, coat: Color(red: 0.62, green: 0.45, blue: 0.3), belly: Color(red: 0.9, green: 0.82, blue: 0.7),
                                      collar: team), feet: feet, len: s * r * 3.0, pose: pose)
        case .archer:
            Sprites.person(ctx, .init(body: team.lighter(0.1), legs: Color(red: 0.35, green: 0.3, blue: 0.22), head: .hood(team.darker(0.3)),
                                      weapon: .bow, bulk: 0.9), feet: feet, h: s * r * 3.0, pose: pose)
        case .shieldbearer:
            Sprites.person(ctx, .init(body: steel.mix(with: team, by: 0.35), head: .helmet(steel.darker(0.1)), weapon: .none,
                                      towerShield: team, bulk: 1.25), feet: feet, h: s * r * 2.6, pose: pose)
        case .bomber:
            Sprites.person(ctx, .init(body: team.darker(0.15), legs: Color(red: 0.3, green: 0.26, blue: 0.24), head: .bandana(gold),
                                      weapon: .bomb, bulk: 1.05), feet: feet, h: s * r * 3.0, pose: pose)
        case .rider:
            let len = s * r * 3.2
            Sprites.animal(ctx, .init(kind: .horse, coat: Color(red: 0.62, green: 0.42, blue: 0.26), mane: Color(red: 0.25, green: 0.16, blue: 0.1)),
                           feet: feet, len: len, pose: pose)
            let bob = pose.moving ? -abs(sin(pose.step)) * 0.04 : 0
            let seat = CGPoint(x: feet.x - len * 0.02 * pose.facing, y: feet.y - len * (0.45 - bob))
            Sprites.person(ctx, .init(body: team, head: .plume(team.lighter(0.2)), weapon: .spear, cape: team.darker(0.3)),
                           feet: seat, h: len * 0.62,
                           pose: .init(facing: pose.facing, attack: pose.attack, flash: pose.flash), shadow: false)
        case .healer:
            Sprites.person(ctx, .init(body: Color(white: 0.96), legs: Color(white: 0.85), head: .hood(team),
                                      weapon: .staff(Color(red: 0.55, green: 1, blue: 0.6)), cape: team.lighter(0.2), bulk: 0.95),
                           feet: feet, h: s * r * 3.0, pose: pose)
        case .giant:
            Sprites.person(ctx, .init(body: team.darker(0.25), skin: Color(red: 0.78, green: 0.66, blue: 0.52),
                                      legs: Color(red: 0.4, green: 0.3, blue: 0.22), head: .horns(steel.darker(0.2)), weapon: .club,
                                      bulk: 1.6, beard: Color(red: 0.45, green: 0.28, blue: 0.15)),
                           feet: feet, h: s * r * 2.5, pose: pose)
        }
    }

    // MARK: - Arrows and blasts

    func paintArrows(_ b: Engine.Battle) {
        for a in b.arrows {
            let len = hypot(a.dx, a.dy)
            guard len > 0 else { continue }
            let (cx, cy) = (a.dx / len, a.dy / len)
            let lift = 1.5
            let tip = p(a.x, a.y - lift), tail = p(a.x - cx * 3, a.y - cy * 3 - lift)
            let trailEnd = p(a.x - cx * 7, a.y - cy * 7 - lift)
            var trail = Path()
            trail.move(to: trailEnd)
            trail.addLine(to: tail)
            ctx.stroke(trail, with: .linearGradient(Gradient(colors: [.white.opacity(0), .white.opacity(0.6)]), startPoint: trailEnd, endPoint: tail),
                       style: StrokeStyle(lineWidth: max(1, s * 0.4), lineCap: .round))
            ctx.fill(Path(ellipseIn: oval(a.x, a.y, 0.8, 0.3)), with: .color(.black.opacity(0.15)))
            var line = Path()
            line.move(to: tail)
            line.addLine(to: tip)
            ctx.stroke(line, with: .color(Color(red: 0.4, green: 0.25, blue: 0.1)), style: StrokeStyle(lineWidth: max(1.2, s * 0.35), lineCap: .round))
            let n = CGPoint(x: -cy, y: cx)
            var head = Path()
            head.move(to: CGPoint(x: tip.x + cx * 0.8 * s, y: tip.y + cy * 0.8 * s))
            head.addLine(to: CGPoint(x: tip.x + n.x * 0.4 * s, y: tip.y + n.y * 0.4 * s))
            head.addLine(to: CGPoint(x: tip.x - n.x * 0.4 * s, y: tip.y - n.y * 0.4 * s))
            head.closeSubpath()
            ctx.fill(head, with: .color(Color(white: 0.8)))
            for side in [-1.0, 1.0] {
                var f = Path()
                f.move(to: tail)
                f.addLine(to: CGPoint(x: tail.x - cx * 0.6 * s + n.x * side * 0.5 * s, y: tail.y - cy * 0.6 * s + n.y * side * 0.5 * s))
                f.addLine(to: CGPoint(x: tail.x + cx * 0.7 * s, y: tail.y + cy * 0.7 * s))
                f.closeSubpath()
                ctx.fill(f, with: .color(.white))
            }
        }
    }

    /// Scorch marks left on the sand under a blast.
    func paintBlastScorch(_ b: Engine.Battle) {
        for blast in b.blasts {
            let t = blast.age / 0.45
            ctx.fill(Path(ellipseIn: oval(blast.x, blast.y, blast.radius * 0.6, blast.radius * 0.4)),
                     with: .radialGradient(Gradient(colors: [.black.opacity(0.3 * (1 - t)), .clear]), center: p(blast.x, blast.y),
                                           startRadius: 0, endRadius: CGFloat(blast.radius * 0.6) * s))
        }
    }

    func paintBlasts(_ b: Engine.Battle) {
        for blast in b.blasts {
            let t = blast.age / 0.45
            let r = blast.radius * (0.4 + 0.6 * sqrt(t))
            let c = p(blast.x, blast.y)
            ctx.fill(Path(ellipseIn: circle(blast.x, blast.y, r)),
                     with: .radialGradient(Gradient(colors: [Color.white.opacity(1 - t), Color.yellow.opacity(0.9 * (1 - t)),
                                                             Color.orange.opacity(0.6 * (1 - t)), Color.red.opacity(0)]),
                                           center: c, startRadius: 0, endRadius: CGFloat(r) * s))
        }
    }
}

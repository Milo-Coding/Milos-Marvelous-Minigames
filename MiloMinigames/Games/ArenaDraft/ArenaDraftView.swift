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
        Canvas { ctx, size in
            ArenaPainter(ctx: ctx, s: s, engine: engine).paint(size)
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
        Circle()
            .fill(ArenaDraftView.blue)
            .overlay(Circle().stroke(.white, lineWidth: 2))
            .overlay(Image(systemName: ArenaDraftView.symbol(k)).font(.system(size: size * 0.5, weight: .bold)).foregroundStyle(.white))
            .frame(width: size, height: size)
            .shadow(color: .black.opacity(0.25), radius: 2, y: 1)
    }
}

/// Draws the arena: sand, the wooden rim, and the armies, lined up while
/// drafting or fighting in a battle.
private struct ArenaPainter {
    typealias Engine = ArenaDraftEngine
    let ctx: GraphicsContext
    let s: CGFloat
    let engine: Engine

    func p(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: CGFloat(x) * s, y: CGFloat(y) * s) }
    func circle(_ x: Double, _ y: Double, _ r: Double) -> CGRect {
        CGRect(x: CGFloat(x - r) * s, y: CGFloat(y - r) * s, width: CGFloat(r * 2) * s, height: CGFloat(r * 2) * s)
    }

    func paint(_ size: CGSize) {
        paintGround(size)
        let fighters = shownFighters()
        paintFighters(fighters)
        if let b = engine.battle, engine.phase != .drafting {
            paintArrows(b)
            paintBlasts(b)
        }
    }

    func shownFighters() -> [Engine.Fighter] {
        if engine.phase == .drafting || engine.battle == nil {
            var id = 0
            return Engine.formation(engine.player, side: .player, firstID: &id)
                + Engine.formation(engine.rival, side: .rival, firstID: &id)
        }
        return engine.battle!.fighters
    }

    func paintGround(_ size: CGSize) {
        let full = CGRect(origin: .zero, size: size)
        ctx.fill(Path(roundedRect: full, cornerRadius: 12), with: .color(Color(red: 0.93, green: 0.85, blue: 0.68)))
        // A few fixed speckles in the sand.
        for i in 0..<40 {
            let x = Double((i * 37) % 97) + 1.5
            let y = Double((i * 53) % 157) + 1.5
            ctx.fill(Path(ellipseIn: circle(x, y, 0.5)), with: .color(Color(red: 0.8, green: 0.7, blue: 0.52).opacity(0.6)))
        }
        // The halfway line.
        var mid = Path()
        mid.move(to: p(4, Engine.height / 2))
        mid.addLine(to: p(Engine.width - 4, Engine.height / 2))
        ctx.stroke(mid, with: .color(.white.opacity(0.35)), style: StrokeStyle(lineWidth: 2, dash: [6, 6]))
        ctx.stroke(Path(roundedRect: full.insetBy(dx: 3, dy: 3), cornerRadius: 12),
                   with: .color(Color(red: 0.55, green: 0.33, blue: 0.18)), lineWidth: 6)
        ctx.stroke(Path(roundedRect: full.insetBy(dx: 7, dy: 7), cornerRadius: 9),
                   with: .color(Color(red: 0.78, green: 0.5, blue: 0.3)), lineWidth: 2)
    }

    func paintFighters(_ fighters: [Engine.Fighter]) {
        var icons: [Int: GraphicsContext.ResolvedImage] = [:]
        for k in Engine.UnitKind.allCases {
            var icon = ctx.resolve(Image(systemName: ArenaDraftView.symbol(k)))
            icon.shading = .color(.white)
            icons[k.rawValue] = icon
        }
        for f in fighters.sorted(by: { $0.y < $1.y }) {
            let r = f.kind.stats.radius * 1.3
            ctx.fill(Path(ellipseIn: CGRect(x: CGFloat(f.x - r) * s, y: CGFloat(f.y + r * 0.5) * s,
                                            width: CGFloat(r * 2) * s, height: CGFloat(r) * s)),
                     with: .color(.black.opacity(0.15)))
            let color = f.side == .player ? ArenaDraftView.blue : ArenaDraftView.red
            ctx.fill(Path(ellipseIn: circle(f.x, f.y, r)), with: .color(color))
            ctx.stroke(Path(ellipseIn: circle(f.x, f.y, r)), with: .color(.white), lineWidth: max(1, s * 0.3))
            if let icon = icons[f.kind.rawValue] {
                ctx.draw(icon, in: circle(f.x, f.y, r * 0.62))
            }
            if f.hp < f.maxHP {
                let w = r * 2
                let back = CGRect(x: CGFloat(f.x - r) * s, y: CGFloat(f.y - r - 1.4) * s, width: CGFloat(w) * s, height: CGFloat(0.7) * s)
                ctx.fill(Path(back), with: .color(.black.opacity(0.3)))
                var front = back
                front.size.width *= CGFloat(max(0, f.hp / f.maxHP))
                ctx.fill(Path(front), with: .color(f.side == .player ? .green : .orange))
            }
        }
    }

    func paintArrows(_ b: Engine.Battle) {
        for a in b.arrows {
            var line = Path()
            line.move(to: p(a.x - a.dx * 2.5, a.y - a.dy * 2.5))
            line.addLine(to: p(a.x, a.y))
            ctx.stroke(line, with: .color(Color(red: 0.35, green: 0.22, blue: 0.1)), lineWidth: max(1, s * 0.35))
        }
    }

    func paintBlasts(_ b: Engine.Battle) {
        for blast in b.blasts {
            let t = blast.age / 0.45
            let r = blast.radius * (0.5 + 0.5 * t)
            ctx.fill(Path(ellipseIn: circle(blast.x, blast.y, r)), with: .color(Color.orange.opacity(0.55 * (1 - t))))
            ctx.stroke(Path(ellipseIn: circle(blast.x, blast.y, r)), with: .color(Color.yellow.opacity(1 - t)), lineWidth: 2)
        }
    }
}

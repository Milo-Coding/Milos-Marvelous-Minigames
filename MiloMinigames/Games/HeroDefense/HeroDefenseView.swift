import SwiftUI

/// What differs between the hero defense Minigames' screens.
struct HeroDefenseStyle {
    let gameID: String
    let variant: HeroDefenseEngine.Variant
    let title: String
    let tint: Color
    let rules: String
}

/// The shared screen for the hero defense Minigames: setup, the field with
/// a camera that follows the Hero, the joystick, Pause and Game Over.
struct HeroDefenseView: View {
    typealias Engine = HeroDefenseEngine

    let style: HeroDefenseStyle
    @State private var game: HeroDefenseGame
    @State private var confirmAbandon = false
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dismiss) private var dismiss

    init(style: HeroDefenseStyle) {
        self.style = style
        _game = State(initialValue: HeroDefenseGame(gameID: style.gameID, variant: style.variant))
    }

    var body: some View {
        Group {
            if let engine = game.engine {
                playing(engine)
            } else {
                PuzzleSetupView(
                    gameID: style.gameID,
                    rules: style.rules + "\n\n" + bestScoresLine(style.gameID),
                    savedSummary: game.pendingSave.map { summary($0) },
                    startNeedsConfirmation: game.newGameNeedsConfirmation,
                    onResume: game.resumeSave,
                    onStart: { game.abandon(); game.newGame($0) }
                )
            }
        }
        .navigationTitle(style.title)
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

    private var isIce: Bool { style.variant == .iceSurvive }

    private func summary(_ e: Engine) -> String {
        isIce
            ? "\(e.difficulty.title) · Night \(e.wave) · \(e.wood) wood · \(e.meat) meat"
            : "\(e.difficulty.title) · Wave \(e.wave) · \(e.gold) gold"
    }

    private func playing(_ engine: Engine) -> some View {
        VStack(spacing: 10) {
            header(engine)
            if isIce { stores(engine) }
            bars(engine)
            GeometryReader { geo in
                field(engine, size: geo.size)
            }
            .clipShape(RoundedRectangle(cornerRadius: 12))
        }
        .padding()
        .sensoryFeedback(.impact(weight: .light), trigger: game.hurt)
        .sensoryFeedback(.success, trigger: game.cheer)
        .sensoryFeedback(.error, trigger: engine.isOver) { _, over in over }
        .overlay {
            if game.isPaused && !engine.isOver {
                pauseCard(engine)
            } else if engine.isOver {
                ScoreCardView(title: "The Base Fell", score: engine.score, best: game.shownBest,
                              isNewBest: game.isNewBest,
                              detail: isIce
                                ? "\(plural(engine.wavesSurvived, "night")) survived · \(plural(engine.kills, "animal"))"
                                : "\(plural(engine.wavesSurvived, "wave")) survived · \(plural(engine.kills, "enemy", "enemies"))",
                              tint: style.tint,
                              onPlayAgain: { game.newGame(engine.difficulty) },
                              onBack: { dismiss() })
                    .transition(.scale.combined(with: .opacity))
            }
        }
        .animation(.spring(duration: 0.35), value: engine.isOver)
    }

    private func header(_ engine: Engine) -> some View {
        HStack(alignment: .bottom) {
            if isIce {
                stat("Nights", "\(engine.wavesSurvived)", big: true)
                Spacer()
                stat(engine.isNight ? "Night" : "Day", engine.isNight
                     ? "\(engine.wave)"
                     : "Dark in \(Int(engine.nextWaveIn.rounded(.up)))s")
            } else {
                stat("Waves", "\(engine.wavesSurvived)", big: true)
                Spacer()
                stat("Wave", engine.isBetweenWaves ? "\(engine.wave + 1) in \(Int(engine.nextWaveIn.rounded(.up)))s" : "\(engine.wave)")
                Spacer()
                stat("Gold", "\(engine.gold)")
            }
            Spacer()
            stat("Best · \(engine.difficulty.title)", "\(game.shownBest)")
        }
        .accessibilityElement(children: .combine)
    }

    /// Ice Survive's banked wood and meat, and what the Hero carries.
    private func stores(_ engine: Engine) -> some View {
        HStack(spacing: 16) {
            Label("\(engine.wood)", systemImage: "tree.fill").foregroundStyle(.brown)
                .accessibilityLabel("\(engine.wood) wood")
            Label("\(engine.meat)", systemImage: "fork.knife").foregroundStyle(.red)
                .accessibilityLabel("\(engine.meat) meat")
            Spacer()
            Label("\(engine.carried)/\(engine.stackSize)", systemImage: "shippingbox.fill")
                .foregroundStyle(engine.carried >= engine.stackSize ? .orange : .secondary)
                .accessibilityLabel("Carrying \(engine.carried) of \(engine.stackSize)")
        }
        .font(.subheadline.bold().monospacedDigit())
    }

    private func stat(_ label: String, _ value: String, big: Bool = false) -> some View {
        VStack(alignment: big ? .leading : .center) {
            Text(label).font(.caption).foregroundStyle(.secondary)
            Text(value)
                .font((big ? Font.title : .title3).bold().monospacedDigit())
                .contentTransition(.numericText())
        }
    }

    private func bars(_ engine: Engine) -> some View {
        HStack(spacing: 12) {
            meter("Base", icon: "building.columns.fill", engine.baseHP, engine.baseMaxHP, .orange)
            meter("Hero", icon: isIce ? "figure.walk" : "figure.equestrian.sports", engine.heroHP, engine.heroMaxHP, .green)
        }
    }

    private func meter(_ name: String, icon: String, _ value: Double, _ max: Double, _ color: Color) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon).foregroundStyle(color)
            ProgressView(value: Swift.max(0, value), total: max)
                .tint(value / max < 0.3 ? .red : color)
        }
        .accessibilityElement()
        .accessibilityLabel("\(name) health")
        .accessibilityValue("\(Int(value)) of \(Int(max))")
    }

    // MARK: - Field

    private func field(_ engine: Engine, size: CGSize) -> some View {
        let camera = Camera(engine: engine, size: size)
        return ZStack {
            TimelineView(.animation(paused: game.isPaused)) { timeline in
                Canvas { ctx, size in
                    let fx = game.fx
                    fx.advance(to: timeline.date)
                    var ctx = ctx
                    ctx.translateBy(x: fx.shakeOffset.width, y: fx.shakeOffset.height)
                    FieldPainter(ctx: ctx, camera: camera, engine: engine, tint: style.tint, fx: fx).paint()
                }
            }
            if let banner = game.banner {
                Text(banner)
                    .font(.headline.weight(.heavy))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(.ultraThinMaterial, in: Capsule())
                    .frame(maxHeight: .infinity, alignment: .top)
                    .padding(.top, 10)
                    .transition(.opacity)
                    .zIndex(1)
                    .allowsHitTesting(false)
            }
            if !engine.isHeroUp {
                Text("Back in \(Int(engine.respawnIn.rounded(.up)))")
                    .font(.title2.bold().monospacedDigit())
                    .foregroundStyle(.white)
                    .shadow(radius: 2)
                    .allowsHitTesting(false)
            }
            joystick
        }
        .animation(.easeInOut(duration: 0.2), value: game.banner)
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { game.stickChanged(start: $0.startLocation, translation: $0.translation) }
                .onEnded { _ in game.releaseStick() }
        )
        .accessibilityElement()
        .accessibilityLabel("Field")
        .accessibilityValue(isIce
            ? "Base \(Int(engine.baseHP)) health, \(engine.wood) wood, \(engine.meat) meat, \(engine.enemies.count) enemies"
            : "Base \(Int(engine.baseHP)) health, \(engine.gold) gold, \(engine.enemies.count) enemies")
        .accessibilityHint("Drag anywhere to move the hero")
        .accessibilityAction(named: "Move up") { game.nudge(dx: 0, dy: -1) }
        .accessibilityAction(named: "Move down") { game.nudge(dx: 0, dy: 1) }
        .accessibilityAction(named: "Move left") { game.nudge(dx: -1, dy: 0) }
        .accessibilityAction(named: "Move right") { game.nudge(dx: 1, dy: 0) }
    }

    @ViewBuilder private var joystick: some View {
        if let stick = game.stick {
            ZStack {
                Circle().stroke(.white.opacity(0.6), lineWidth: 3)
                    .frame(width: HeroDefenseGame.stickReach * 2, height: HeroDefenseGame.stickReach * 2)
                Circle().fill(.white.opacity(0.7))
                    .frame(width: 34, height: 34)
                    .offset(stick.offset)
            }
            .position(stick.origin)
            .allowsHitTesting(false)
        }
    }

    // MARK: - Pause

    private func pauseCard(_ engine: Engine) -> some View {
        ZStack {
            Rectangle().fill(.background).ignoresSafeArea()
            VStack(spacing: 14) {
                Image(systemName: "pause.circle.fill").font(.system(size: 56)).foregroundStyle(style.tint)
                Text("Paused").font(.largeTitle.bold())
                Text(summary(engine))
                    .foregroundStyle(.secondary)
                Button("Resume") { withAnimation { game.resume() } }
                    .buttonStyle(.borderedProminent)
                    .tint(style.tint)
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

/// Maps field units to points: about 100 units across, centered on the
/// Hero but never past the edge of the field.
struct Camera {
    let scale: CGFloat
    let originX: Double
    let originY: Double
    /// How much of the field shows, in units.
    let viewW: Double
    let viewH: Double

    init(engine: HeroDefenseEngine, size: CGSize) {
        typealias E = HeroDefenseEngine
        scale = size.width / 100
        let viewW = Double(size.width / max(1, scale)), viewH = Double(size.height / max(1, scale))
        self.viewW = viewW
        self.viewH = viewH
        func clamp(_ v: Double, _ view: Double, _ field: Double) -> Double {
            view >= field ? (field - view) / 2 : min(max(0, v - view / 2), field - view)
        }
        let followX = engine.isHeroUp ? engine.heroX : E.baseX
        let followY = engine.isHeroUp ? engine.heroY : E.baseY
        originX = clamp(followX, viewW, E.width)
        originY = clamp(followY, viewH, E.height)
    }

    func point(_ x: Double, _ y: Double) -> CGPoint {
        CGPoint(x: CGFloat(x - originX) * scale, y: CGFloat(y - originY) * scale)
    }

    func rect(_ x: Double, _ y: Double, _ r: Double) -> CGRect {
        rect(x, y, r, r)
    }

    func rect(_ x: Double, _ y: Double, _ hw: Double, _ hh: Double) -> CGRect {
        let c = point(x, y)
        return CGRect(x: c.x - CGFloat(hw) * scale, y: c.y - CGFloat(hh) * scale,
                      width: CGFloat(hw * 2) * scale, height: CGFloat(hh * 2) * scale)
    }

    func len(_ v: Double) -> CGFloat { CGFloat(v) * scale }
}

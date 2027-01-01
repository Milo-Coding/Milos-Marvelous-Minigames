import SwiftUI

/// What differs between the hero defense Minigames' screens.
struct HeroDefenseStyle {
    let gameID: String
    let variant: HeroDefenseEngine.Variant
    let title: String
    let tint: Color
    let rules: String
    /// What a run pays, and where it's spent.
    let currency: String
    let currencyIcon: String
    let shop: String
}

/// The shared screen for the hero defense Minigames: the field with a camera
/// that follows the Hero, the joystick and the numbers on top.
struct HeroDefenseView: View {
    typealias Engine = HeroDefenseEngine

    let style: HeroDefenseStyle
    @State private var game: HeroDefenseGame

    init(style: HeroDefenseStyle) {
        self.style = style
        _game = State(initialValue: HeroDefenseGame(gameID: style.gameID, variant: style.variant))
    }

    private var isIce: Bool { style.variant == .iceSurvive }
    private var unit: String { isIce ? "night" : "wave" }

    var body: some View {
        RunScreen(session: game.session, title: style.title, tint: style.tint, rules: style.rules,
                  summary: { e in "\(isIce ? "Night" : "Wave") \(max(1, e.wave)) · \(e.variant.baseNames[e.level(.base) - 1])" },
                  result: { e in ("The Base Fell", "\(plural(e.kills, isIce ? "animal" : "enemy", isIce ? "animals" : "enemies")) · +\(e.reward) \(style.currency)") },
                  unit: unit, backdrop: AnyView(FieldBackdrop(style: style)), isDarkScene: true, isCompact: true,
                  startButton: (title: style.shop, icon: "hammer.fill"), onPlay: game.play,
                  options: { Workshop(shop: game.shop, title: style.shop, currency: style.currency, icon: style.currencyIcon, tint: style.tint) },
                  board: playing)
    }

    private func playing(_ engine: Engine) -> some View {
        GeometryReader { geo in
            let inset = geo.safeAreaInsets
            let size = CGSize(width: geo.size.width, height: geo.size.height + inset.top + inset.bottom)
            field(engine, size: size, top: inset.top + 84).frame(width: size.width, height: size.height).offset(y: -inset.top)
        }
        .overlay(alignment: .top) { top(engine).allowsHitTesting(false) }
        .sensoryFeedback(.impact(weight: .light), trigger: game.hurt)
        .sensoryFeedback(.success, trigger: game.cheer)
        .sensoryFeedback(.error, trigger: engine.isOver) { _, over in over }
        .animation(.easeInOut(duration: 0.2), value: game.banner?.id)
    }

    // MARK: - Numbers

    private func top(_ engine: Engine) -> some View {
        VStack(spacing: 8) {
            RunHeader(score: engine.score, best: game.session.shownBest, stats: isIce
                ? [("Wood", "\(engine.wood)"), ("Meat", "\(engine.meat)"), ("Carrying", "\(engine.carried)/\(engine.stackSize)")]
                : [("Gold", engine.gold.formatted())])
            HStack(spacing: 10) {
                meter("Base", "building.columns.fill", engine.baseHP, engine.baseMaxHP, .orange)
                meter("Hero", isIce ? "figure.walk" : "figure.equestrian.sports", engine.heroHP, engine.heroMaxHP, .green)
                clock(engine)
            }
            if let banner = game.banner {
                Text(banner.text).font(.system(.headline, design: .rounded, weight: .heavy))
                    .padding(.horizontal, 16).padding(.vertical, 8)
                    .background(.black.opacity(0.55), in: Capsule())
                    .id(banner.id).transition(.opacity)
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 16).padding(.top, 4)
    }

    private func clock(_ engine: Engine) -> some View {
        let next = "\(Int(max(0, engine.nextWaveIn).rounded(.up)))s"
        return Label(engine.isBetweenWaves ? next : "\(isIce ? "Night" : "Wave") \(engine.wave)",
                     systemImage: isIce ? (engine.isNight ? "moon.stars.fill" : "sun.max.fill") : (engine.isBetweenWaves ? "hourglass" : "flag.fill"))
            .font(.system(.footnote, design: .rounded, weight: .heavy).monospacedDigit())
            .lineLimit(1).fixedSize()
            .padding(.horizontal, 10).frame(height: 24)
            .background(.black.opacity(0.45), in: Capsule())
            .accessibilityLabel(engine.isBetweenWaves ? "Next \(unit) in \(next)" : "\(unit) \(engine.wave)")
    }

    private func meter(_ name: String, _ icon: String, _ value: Double, _ most: Double, _ color: Color) -> some View {
        let share = max(0, min(1, value / most)), c = share < 0.3 ? .red : color
        return Capsule().fill(.black.opacity(0.45))
            .overlay(alignment: .leading) {
                GeometryReader { g in
                    Capsule().fill(LinearGradient(colors: [c.lighter(0.25), c.darker(0.1)], startPoint: .top, endPoint: .bottom))
                        .frame(width: max(24, g.size.width * share))
                }
            }
            .overlay(alignment: .leading) { Image(systemName: icon).font(.system(size: 12, weight: .bold)).padding(.leading, 7) }
            .frame(height: 24)
            .accessibilityElement()
            .accessibilityLabel("\(name) health")
            .accessibilityValue("\(Int(max(0, value))) of \(Int(most))")
    }

    // MARK: - Field

    private func field(_ engine: Engine, size: CGSize, top: CGFloat) -> some View {
        scene(engine, camera: Camera(engine: engine, size: size, top: top), top: top)
            .overlay { respawnClock(engine) }
            .overlay { joystick }
            .contentShape(Rectangle())
            .gesture(drag)
            .accessibilityElement()
            .accessibilityLabel("Field")
            .accessibilityValue(spoken(engine))
            .accessibilityHint("Drag anywhere to move the hero")
            .accessibilityActions {
                Button("Move up") { game.nudge(dx: 0, dy: -1) }
                Button("Move down") { game.nudge(dx: 0, dy: 1) }
                Button("Move left") { game.nudge(dx: -1, dy: 0) }
                Button("Move right") { game.nudge(dx: 1, dy: 0) }
            }
    }

    private func scene(_ engine: Engine, camera: Camera, top: CGFloat) -> some View {
        TimelineView(.animation(paused: game.session.isPaused)) { timeline in
            Canvas { ctx, size in draw(engine, camera, in: ctx, size: size, top: top, at: timeline.date) }
        }
    }

    private var drag: some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { game.stickChanged(start: $0.startLocation, translation: $0.translation) }
            .onEnded { _ in game.releaseStick() }
    }

    @ViewBuilder private func respawnClock(_ engine: Engine) -> some View {
        if !engine.isHeroUp, !engine.isOver {
            Text("Back in \(Int(engine.respawnIn.rounded(.up)))")
                .font(.system(.title, design: .rounded, weight: .heavy).monospacedDigit())
                .foregroundStyle(.white).shadow(color: .black, radius: 3)
        }
    }

    private func draw(_ engine: Engine, _ camera: Camera, in context: GraphicsContext, size: CGSize, top: CGFloat, at date: Date) {
        let fx = game.fx
        fx.advance(to: date)
        var ctx = context
        ctx.translateBy(x: fx.shakeOffset.width, y: fx.shakeOffset.height)
        let painter = FieldPainter(ctx: ctx, camera: camera, engine: engine, tint: style.tint, fx: fx)
        painter.paint()
        painter.paintPopups(game.popups)
        painter.paintPointers(in: size, top: top)
        // Shade up top, so the numbers there stay readable.
        let shade = Gradient(colors: [.black.opacity(0.55), .black.opacity(0.3), .clear])
        ctx.fill(Path(CGRect(x: -20, y: -20, width: size.width + 40, height: top + 60)),
                 with: .linearGradient(shade, startPoint: .zero, endPoint: CGPoint(x: 0, y: top + 40)))
    }

    /// The state of the field in words, for VoiceOver.
    private func spoken(_ engine: Engine) -> String {
        let stores = isIce ? "\(engine.wood) wood, \(engine.meat) meat" : "\(engine.gold) gold"
        return "Base \(Int(engine.baseHP)) health, \(stores), \(plural(engine.enemies.count, "enemy", "enemies"))"
    }

    @ViewBuilder private var joystick: some View {
        if let stick = game.stick {
            ZStack {
                Circle().fill(.black.opacity(0.15)).stroke(.white.opacity(0.6), lineWidth: 3)
                    .frame(width: HeroDefenseGame.stickReach * 2, height: HeroDefenseGame.stickReach * 2)
                Circle().fill(.white.opacity(0.75))
                    .frame(width: 34, height: 34)
                    .offset(stick.offset)
            }
            .position(stick.origin)
            .allowsHitTesting(false)
        }
    }
}

/// The field before anything happens, behind the start screen.
private struct FieldBackdrop: View {
    let style: HeroDefenseStyle

    var body: some View {
        Canvas { ctx, size in
            let engine = HeroDefenseEngine(variant: style.variant, seed: 1)
            FieldPainter(ctx: ctx, camera: Camera(engine: engine, size: size, top: 0), engine: engine, tint: style.tint, fx: GameFX()).paint(isScene: true)
            // Snow is too bright for the title: dusk falls on the start screen.
            if style.variant == .iceSurvive { ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color(red: 0.06, green: 0.1, blue: 0.24).opacity(0.5))) }
        }
    }
}

/// Maps field units to points: about 100 units across, centered on the
/// Hero, and hardly past the edge of the field.
struct Camera {
    let scale: CGFloat
    let originX: Double
    let originY: Double
    /// How much of the field shows, in units.
    let viewW: Double
    let viewH: Double

    /// `top` is the height the numbers cover, which the field may scroll out from under.
    init(engine: HeroDefenseEngine, size: CGSize, top: CGFloat) {
        scale = max(1, max(size.width / 100, size.height / 230))
        viewW = Double(size.width / scale)
        viewH = Double(size.height / scale)
        let covered = Double(top / scale)
        func clamp(_ v: Double, _ view: Double, _ field: Double, before: Double = 0, after: Double = 0) -> Double {
            view >= field + before + after ? (field - view) / 2 : min(max(-before, v), field + after - view)
        }
        let isUp = engine.isHeroUp
        originX = clamp((isUp ? engine.heroX : engine.baseX) - viewW / 2, viewW, engine.width)
        originY = clamp((isUp ? engine.heroY : engine.baseY) - (viewH + covered) / 2, viewH, engine.height, before: covered, after: 8)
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

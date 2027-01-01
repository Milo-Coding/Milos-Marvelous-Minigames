import SwiftUI

struct ArenaDraftView: View {
    typealias Engine = ArenaDraftEngine

    @State private var game = ArenaDraftGame()

    static let tint = Color(red: 0.93, green: 0.5, blue: 0.13)
    static let blue = Color(red: 0.25, green: 0.45, blue: 0.95)
    static let red = Color(red: 0.88, green: 0.25, blue: 0.25)

    static let rules = """
        Draft an army, watch it fight, and climb past ten Rivals to the Champion.

        • Before each Round you pick one of two cards, three times in the first Round and twice after, plus once more if you lost the last Round. A card brings units, or makes a kind you have tougher or stronger.
        • Your Rival drafts too. You can see their army, but not this Round's picks until the battle starts.
        • The armies fight on their own. The side that's wiped out loses a heart; after 45 seconds, the side with more health left wins the Round. Armies carry over from Round to Round.
        • You both have two hearts, and three against the Champion. Lose them all and the climb is over.
        • Beat a Rival and you train a kind of unit. That upgrade stays for the rest of the climb, but each Rival is tougher than the last.

        Footmen hold the line. Hounds are fast and catch archers. Archers shoot from the back. Shieldbearers are tough and block arrows. Bombers blow up crowds. Riders charge past the front to the archers and healers. Healers mend their allies. The giant is huge and knocks foes back.

        Beat the Champion and you've won. You can keep climbing: everyone comes back, tougher.
        """

    var body: some View {
        RunScreen(session: game.session, title: "Arena Draft", tint: Self.tint, rules: Self.rules,
                  summary: { "\(plural($0.matchesWon, "Rival")) beaten · \($0.opponent.name), Round \($0.round)" },
                  result: { ($0.hasWonTheClimb ? "What a Climb!" : "Beaten by \($0.opponent.name)", "on rung \($0.match)") },
                  unit: "Rival", backdrop: AnyView(Stands()), isDarkScene: true,
                  onPlay: { game.session.play(Engine()) },
                  board: playing)
    }

    private func playing(_ engine: Engine) -> some View {
        VStack(spacing: 8) {
            header(engine).padding(.horizontal, 16)
            arena(engine)
            footer(engine).padding(.horizontal, 16)
        }
        .padding(.bottom, 8)
        .sensoryFeedback(.success, trigger: engine.lastResult) { _, r in r == .won }
        .sensoryFeedback(.impact(weight: .heavy), trigger: engine.lastResult) { _, r in r == .lost }
        .animation(.spring(duration: 0.35), value: engine.phase)
    }

    // MARK: - Header and footer

    private func header(_ engine: Engine) -> some View {
        let most = Engine.hearts(engine.match)
        return VStack(spacing: 8) {
            HStack(spacing: 10) {
                side("You", hearts: engine.playerHearts, of: most, color: Self.blue.lighter(0.35), alignment: .leading)
                Spacer(minLength: 0)
                Text(engine.phase == .training ? "Training" : "Round \(engine.round)").font(.system(.headline, design: .rounded, weight: .heavy))
                Spacer(minLength: 0)
                side(engine.opponent.name, hearts: engine.rivalHearts, of: most, color: Self.red.lighter(0.4), alignment: .trailing)
                RivalFace(match: engine.match, size: 44)
            }
            ladder(engine)
        }
    }

    private func side(_ name: String, hearts: Int, of most: Int, color: Color, alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: 2) {
            Text(name).font(.system(.headline, design: .rounded, weight: .heavy)).foregroundStyle(color).lineLimit(1).minimumScaleFactor(0.7)
            HStack(spacing: 3) {
                ForEach(0..<most, id: \.self) { i in
                    Image(systemName: i < hearts ? "heart.fill" : "heart").foregroundStyle(i < hearts ? Color.red : .white.opacity(0.4))
                }
            }
            .accessibilityElement()
            .accessibilityLabel(plural(hearts, "heart"))
        }
        .frame(minWidth: 70, alignment: alignment == .leading ? .leading : .trailing)
    }

    /// The climb: a rung for every Rival, with the crown at the end.
    private func ladder(_ engine: Engine) -> some View {
        let count = Engine.rivals.count, lap = (engine.match - 1) / count, now = (engine.match - 1) % count
        return HStack(spacing: 4) {
            if lap > 0 { Text("×\(lap + 1)").font(.system(.caption, design: .rounded, weight: .heavy)).foregroundStyle(.yellow) }
            ForEach(0..<count, id: \.self) { k in
                Capsule()
                    .fill(k < now ? AnyShapeStyle(Color.yellow.gradient) : k == now ? AnyShapeStyle(Color.white) : AnyShapeStyle(Color.white.opacity(0.2)))
                    .frame(height: k == now ? 8 : 5)
            }
            Image(systemName: "crown.fill").font(.caption).foregroundStyle(engine.hasWonTheClimb ? .yellow : .white.opacity(0.5))
        }
        .accessibilityElement()
        .accessibilityLabel("Rung \(engine.match). \(plural(engine.matchesWon, "Rival")) beaten.")
    }

    @ViewBuilder private func footer(_ engine: Engine) -> some View {
        HStack {
            switch engine.phase {
            case .drafting:
                Text("Pick \(engine.picksThisRound - engine.picksLeft + 1) of \(engine.picksThisRound)").font(.system(.headline, design: .rounded, weight: .heavy))
                Spacer()
                Text("\(engine.opponent.name) picks \(engine.rivalPicks.count)").font(.system(.subheadline, design: .rounded, weight: .medium)).foregroundStyle(.secondary)
            case .battle:
                if let b = engine.battle {
                    Label(b.time < 0 ? "Get ready" : "\(max(0, Int(Engine.roundLimit - b.time)))s", systemImage: "timer")
                        .font(.system(.headline, design: .rounded, weight: .heavy).monospacedDigit())
                }
                Spacer()
                Toggle(isOn: $game.isFast) { Label("2×", systemImage: "forward.fill").font(.system(.headline, design: .rounded, weight: .heavy)) }
                    .toggleStyle(.button)
                    .tint(Self.tint)
            case .training, .roundOver, .runOver:
                Spacer()
            }
        }
        .frame(height: 36)
    }

    // MARK: - Arena

    private func arena(_ engine: Engine) -> some View {
        GeometryReader { geo in
            let margin = ArenaPainter.margin
            let s = min(geo.size.width / (Engine.width + margin * 2), geo.size.height / (Engine.height + margin * 2))
            let origin = CGPoint(x: (geo.size.width - Engine.width * s) / 2, y: (geo.size.height - Engine.height * s) / 2)
            TimelineView(.animation(paused: game.session.isPaused)) { timeline in
                Canvas { ctx, size in
                    game.fx.advance(to: timeline.date)
                    ArenaPainter(ctx: ctx, s: s, engine: engine, fx: game.fx).paint(size, origin: origin)
                }
            }
            .overlay { arenaOverlay(engine) }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Arena")
    }

    @ViewBuilder private func arenaOverlay(_ engine: Engine) -> some View {
        switch engine.phase {
        case .training:
            VStack(spacing: 14) {
                sign("Pick What to Train", "It stays for the rest of the climb.")
                cards(engine, spacing: 8)
            }
            .padding(.horizontal, 14)
            .transition(.scale.combined(with: .opacity))
        case .drafting:
            VStack(spacing: 14) {
                if engine.round == 1, engine.picksLeft == engine.picksThisRound {
                    HStack(spacing: 14) {
                        RivalFace(match: engine.match, size: 78)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(Engine.isChampion(engine.match) ? "The final rung" : "Rung \(engine.match)").font(.system(.caption, design: .rounded, weight: .bold)).foregroundStyle(.white.opacity(0.7))
                            Text(engine.opponent.name).font(.system(.title, design: .rounded, weight: .heavy))
                            Text(engine.opponent.style).font(.system(.subheadline, design: .rounded, weight: .medium)).foregroundStyle(.white.opacity(0.85))
                        }
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 18).padding(.vertical, 12)
                    .background(.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 22))
                }
                cards(engine, spacing: 12)
            }
            .padding(.horizontal, 36)
            .transition(.scale.combined(with: .opacity))
        case .battle:
            if let b = engine.battle, b.time < 0 { sign("Round \(engine.round)") }
        case .roundOver:
            VStack(spacing: 14) {
                sign(roundTitle(engine), engine.matchWon && Engine.isChampion(engine.match) ? "You won the climb. Keep going if you dare!" : nil)
                Button { withAnimation { game.proceed() } } label: {
                    Label(engine.matchWon ? "Keep Climbing" : "Next Round", systemImage: engine.matchWon ? "arrow.up" : "arrow.right").padding(.horizontal, 20)
                }
                .buttonStyle(ToyButtonStyle(tint: Self.tint))
                .frame(maxWidth: 260)
            }
        case .runOver:
            EmptyView()
        }
    }

    private func cards(_ engine: Engine, spacing: CGFloat) -> some View {
        HStack(spacing: spacing) {
            ForEach(Array(engine.offer.enumerated()), id: \.offset) { i, card in
                Button { withAnimation(.snappy) { game.pick(i) } } label: { CardView(card: card) }
                    .buttonStyle(.plain)
            }
        }
    }

    private func roundTitle(_ engine: Engine) -> String {
        if engine.matchWon { return Engine.isChampion(engine.match) ? "Champion Beaten!" : "\(engine.opponent.name) Is Beaten!" }
        switch engine.lastResult {
        case .won: return "Round Won!"
        case .lost: return "Round Lost"
        default: return "Draw"
        }
    }

    private func sign(_ text: String, _ note: String? = nil) -> some View {
        VStack(spacing: 2) {
            Text(text).font(.system(size: 30, weight: .heavy, design: .rounded)).lineLimit(1).minimumScaleFactor(0.5)
            if let note { Text(note).font(.system(.subheadline, design: .rounded, weight: .medium)).opacity(0.85) }
        }
        .foregroundStyle(.white)
        .multilineTextAlignment(.center)
        .padding(.horizontal, 24).padding(.vertical, 10)
        .background(.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 24))
        .allowsHitTesting(false)
    }
}

/// The dark stone of the stands, behind everything.
private struct Stands: View {
    var body: some View {
        Canvas { ctx, size in
            let stone = Color(red: 0.25, green: 0.17, blue: 0.15)
            ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(stone.darker(0.45)))
            for (row, y) in stride(from: 0.0, to: size.height, by: 30).enumerated() {
                for x in stride(from: row.isMultiple(of: 2) ? -32.0 : 0, to: size.width, by: 64) {
                    let k = abs(sin(x * 12.9898 + y * 78.233) * 43758.5453).truncatingRemainder(dividingBy: 1)
                    ctx.fill(Path(roundedRect: CGRect(x: x + 1, y: y + 1, width: 62, height: 28), cornerRadius: 4), with: .color(stone.mix(with: .black, by: 0.1 + k * 0.25)))
                }
            }
        }
    }
}

/// A Rival's portrait: one of their favorite units, framed.
private struct RivalFace: View {
    typealias Engine = ArenaDraftEngine
    let match: Int
    let size: CGFloat

    /// Rivals without favorites, in order of the climb.
    private var kind: Engine.UnitKind { Engine.rival(match).favorites.first ?? (Engine.isChampion(match) ? .rider : .archer) }

    var body: some View {
        let isChampion = Engine.isChampion(match)
        Canvas { ctx, area in
            let low = kind == .hound || kind == .rider
            // Close up, so the face fills the frame.
            ArenaPainter.drawUnit(ctx, kind, side: .rival, feet: CGPoint(x: area.width / 2, y: area.height * (low ? 0.95 : 1.15)),
                                  unit: area.height / kind.stats.radius / (low ? 3.9 : 2.9), pose: .init(facing: -1), time: 0)
        }
        .frame(width: size, height: size)
        .background(LinearGradient(colors: isChampion ? [.yellow, .orange] : [Color(red: 0.98, green: 0.82, blue: 0.6), Color(red: 0.85, green: 0.5, blue: 0.35)], startPoint: .top, endPoint: .bottom))
        .clipShape(RoundedRectangle(cornerRadius: size * 0.28))
        .overlay { RoundedRectangle(cornerRadius: size * 0.28).strokeBorder(isChampion ? .yellow : .white.opacity(0.7), lineWidth: max(2, size * 0.045)) }
        .overlay(alignment: .top) {
            if isChampion { Image(systemName: "crown.fill").font(.system(size: size * 0.3)).foregroundStyle(.yellow).shadow(radius: 1).offset(y: -size * 0.2) }
        }
        .accessibilityHidden(true)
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
            VStack(spacing: 2) {
                Text(title).font(.system(.headline, design: .rounded, weight: .heavy))
                Text(note).font(.system(.caption, design: .rounded, weight: .semibold)).opacity(0.95)
            }
            .lineLimit(2)
            .minimumScaleFactor(0.7)
            .multilineTextAlignment(.center)
            .foregroundStyle(.white)
            .shadow(color: .black.opacity(0.35), radius: 1)
            .frame(maxWidth: .infinity, minHeight: 74)
            .padding(.horizontal, 6)
            .background(card.isUpgrade ? Color(red: 0.5, green: 0.3, blue: 0.7) : Color(red: 0.85, green: 0.42, blue: 0.17))
        }
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color(red: 0.75, green: 0.42, blue: 0.2), lineWidth: 3))
        .shadow(color: .black.opacity(0.25), radius: 6, y: 3)
        .frame(maxWidth: 160)
        .accessibilityElement()
        .accessibilityLabel("\(title). \(note)")
        .accessibilityAddTraits(.isButton)
    }

    private var title: String {
        switch card {
        case .units(let k, let n): "+\(n) \(n == 1 && k == .giant ? "Giant" : k.name)"
        case .tougher(let k): "Tougher \(k.name)"
        case .stronger(let k): "Stronger \(k.name)"
        }
    }

    private var note: String {
        switch card {
        case .tougher: return "40% more health"
        case .stronger(.healer): return "Mend 35% more"
        case .stronger: return "Hit 35% harder"
        case .units(let k, _):
            return switch k {
            case .footman: "Hold the line"
            case .hound: "Fast, catch archers"
            case .archer: "Shoot from the back"
            case .shieldbearer: "Tough, block arrows"
            case .bomber: "Blow up crowds"
            case .rider: "Charge the back row"
            case .healer: "Mend their allies"
            case .giant: "Huge, knocks foes back"
            }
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
        .frame(width: size * 2.4, height: size * 2.3)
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
    /// Room for the crowd around the arena.
    static let margin = 9.0

    private var time: Double { fx.time }

    func p(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: CGFloat(x) * s, y: CGFloat(y) * s) }
    func circle(_ x: Double, _ y: Double, _ r: Double) -> CGRect {
        CGRect(x: CGFloat(x - r) * s, y: CGFloat(y - r) * s, width: CGFloat(r * 2) * s, height: CGFloat(r * 2) * s)
    }
    func oval(_ x: Double, _ y: Double, _ rx: Double, _ ry: Double) -> CGRect {
        CGRect(x: CGFloat(x - rx) * s, y: CGFloat(y - ry) * s, width: CGFloat(rx * 2) * s, height: CGFloat(ry * 2) * s)
    }

    func paint(_ area: CGSize, origin: CGPoint) {
        let fighters = shownFighters()
        watch(fighters)
        var world = ctx
        let shake = fx.shakeOffset
        world.translateBy(x: origin.x + shake.width, y: origin.y + shake.height)
        let painter = ArenaPainter(ctx: world, s: s, engine: engine, fx: fx)
        painter.paintCrowd(sideways: origin.x / s, up: origin.y / s)
        painter.paintGround(CGSize(width: Engine.width * s, height: Engine.height * s))
        if let b = engine.battle, engine.phase != .drafting && engine.phase != .training {
            painter.paintBlastScorch(b)
        }
        painter.paintFighters(fighters)
        if let b = engine.battle, engine.phase != .drafting && engine.phase != .training {
            painter.paintArrows(b)
            painter.paintBlasts(b)
        }
        fx.draw(in: world, unit: s) { painter.p($0, $1) }
    }

    func shownFighters() -> [Engine.Fighter] {
        if engine.battle == nil {
            var id = 0
            return Engine.formation(engine.player, side: .player, firstID: &id)
                + Engine.formation(engine.rival, side: .rival, firstID: &id)
        }
        return engine.battle!.fighters
    }

    /// Hit flashes and death puffs while a battle is on; nothing is tracked
    /// while drafting, so armies lining up don't read as deaths.
    private func watch(_ fighters: [Engine.Fighter]) {
        guard let b = engine.battle, engine.phase != .drafting && engine.phase != .training else {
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

    /// Rows of people on the stands. They bob along, and jump when a Round is won.
    func paintCrowd(sideways: Double, up: Double) {
        let cheers = engine.phase == .roundOver, isCalm = UIAccessibility.isReduceMotionEnabled
        let shirts: [Color] = [.red, .blue, .yellow, .green, .orange, .purple, .white, .teal]
        let skins = [Color(red: 0.98, green: 0.82, blue: 0.68), Color(red: 0.8, green: 0.58, blue: 0.42), Color(red: 0.5, green: 0.33, blue: 0.23)]
        func person(_ x: Double, _ y: Double, _ seed: Int) {
            let k = abs(sin(Double(seed) * 12.9898) * 43758.5453)
            guard k.truncatingRemainder(dividingBy: 1) > 0.12 else { return } // An empty seat here and there.
            let wave = sin(time * (cheers ? 11 : 2.2) + k), hop = isCalm ? 0 : cheers ? max(0, wave) * 1.6 : wave * 0.25
            let shirt = shirts[Int(k) % shirts.count].mix(with: .black, by: 0.42)
            ctx.fill(Path(roundedRect: CGRect(x: (x - 1.5) * s, y: (y - hop + 0.5) * s, width: 3 * s, height: 3 * s), cornerRadius: s), with: .color(shirt))
            ctx.fill(Path(ellipseIn: circle(x, y - hop - 0.4, 1.2)), with: .color(skins[Int(k / 7) % skins.count].darker(0.15)))
        }
        let step = 4.2
        func seats(_ from: Double, _ to: Double) -> StrideTo<Double> { stride(from: from, to: to, by: step) }
        for row in stride(from: Int(up / step), through: 0, by: -1) {
            let y = -4.5 - Double(row) * step
            for (i, x) in seats(-sideways - 2 + (row.isMultiple(of: 2) ? 0 : step / 2), Engine.width + sideways + 2).enumerated() { person(x, y, row * 97 + i) }
        }
        for (i, y) in seats(0, Engine.height).enumerated() {
            for column in 0...Int(sideways / step) {
                let out = 3.6 + Double(column) * step
                person(-out, y + (column.isMultiple(of: 2) ? 0 : 2), 1000 + i * 31 + column)
                person(Engine.width + out, y + (column.isMultiple(of: 2) ? 0 : 2), 3000 + i * 37 + column)
            }
        }
        for row in 0...Int(up / step) {
            let y = Engine.height + 3.5 + Double(row) * step
            for (i, x) in seats(-sideways - 2 + (row.isMultiple(of: 2) ? 0 : step / 2), Engine.width + sideways + 2).enumerated() { person(x, y, 5000 + row * 89 + i) }
        }
    }

    /// The arena changes as the climb goes on: sand, grass, frost, then the
    /// Champion's marble.
    private var floor: Color {
        let rung = (engine.match - 1) % Engine.rivals.count
        return [Color(red: 0.93, green: 0.84, blue: 0.64), Color(red: 0.62, green: 0.76, blue: 0.45), Color(red: 0.8, green: 0.88, blue: 0.95), Color(red: 0.86, green: 0.8, blue: 0.88)][min(3, rung / 3)]
    }

    func paintGround(_ size: CGSize) {
        let full = CGRect(origin: .zero, size: size)
        let sand = floor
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
        var inside = ctx
        inside.clip(to: Path(roundedRect: full, cornerRadius: 12))
        inside.stroke(rake, with: .color(sand.darker(0.1).opacity(0.2)), lineWidth: max(1, s * 0.25))
        // Pebbles and footprints.
        for (x, y, k) in Self.pebbles {
            if k < 0.6 {
                let r = oval(x, y, 0.35 + k * 0.4, 0.25 + k * 0.3)
                ctx.shaded(Path(ellipseIn: r), in: r, sand.darker(0.25))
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
        let battling = engine.phase != .drafting && engine.phase != .training && engine.battle != nil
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

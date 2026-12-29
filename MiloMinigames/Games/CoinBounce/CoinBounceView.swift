import SwiftUI

struct CoinBounceView: View {
    typealias Engine = CoinBounceEngine

    @State private var game = CoinBounceGame()
    @State private var confirmAbandon = false
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dismiss) private var dismiss

    static let tint = Color(red: 0.18, green: 0.62, blue: 0.27)
    static let rules = "Coins drop off the belt into the drum. Every time one hits a striped pad it's thrown back up and pays you: copper $1, gold $3, emerald $9, sapphire $27, ruby $81, diamond $243. Spend the cash as you go. Add Coin drops in another copper coin, up to \(Engine.maxCoins). Merge turns two coins of your lowest matching kind into one of the next, worth three times as much, and makes room for more. Add Pad puts a pad on another wall, up to \(Engine.maxPads). Everything costs more each time you buy it. Spending never sets you back: earn the goal in all, before time runs out. A coin that hops out rides the belt again."

    var body: some View {
        Group {
            if let engine = game.engine {
                playing(engine)
            } else {
                PuzzleSetupView(
                    gameID: CoinBounceGame.gameID,
                    rules: Self.rules,
                    savedSummary: game.pendingSave.map { summary($0) },
                    startNeedsConfirmation: game.newGameNeedsConfirmation,
                    onResume: game.resumeSave,
                    onStart: { game.abandon(); game.newGame($0) }
                )
            }
        }
        .navigationTitle("Coin Bounce")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let engine = game.engine {
                if !engine.isFinished && !game.isPaused {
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

    private func summary(_ e: Engine) -> String {
        "\(e.difficulty.title) · $\(e.earned)/$\(e.goal) · \(clockText(e.timeLeft)) left"
    }

    private func playing(_ engine: Engine) -> some View {
        VStack(spacing: 12) {
            header(engine)
            GeometryReader { geo in
                let s = min(geo.size.width / Engine.width, geo.size.height / Engine.height)
                field(engine, scale: s)
                    .frame(width: Engine.width * s, height: Engine.height * s)
                    .frame(width: geo.size.width, height: geo.size.height)
            }
            shop(engine)
        }
        .padding()
        .allowsHitTesting(!game.isPaused && !engine.isFinished)
        .accessibilityHidden(game.isPaused)
        .sensoryFeedback(.impact(weight: .light), trigger: game.bought)
        .sensoryFeedback(trigger: engine.isFinished) { _, over in
            over ? (engine.isWon ? .success : .error) : nil
        }
        .overlay {
            if game.isPaused && !engine.isFinished {
                pauseCard(engine)
            } else if engine.isFinished {
                endCard(engine).transition(.scale(scale: 0.6).combined(with: .opacity))
            }
        }
        .animation(.spring(duration: 0.5, bounce: 0.4), value: engine.isFinished)
    }

    private func header(_ engine: Engine) -> some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading) {
                Text("Time").font(.caption).foregroundStyle(.secondary)
                Text(clockText(engine.timeLeft))
                    .font(.title3.bold().monospacedDigit())
                    .foregroundStyle(engine.timeLeft < 20 ? .red : .primary)
            }
            .frame(minWidth: 60, alignment: .leading)
            VStack(spacing: 3) {
                Text("Goal").font(.caption).foregroundStyle(.secondary)
                Text(verbatim: "$\(min(engine.earned, engine.goal)) / $\(engine.goal)")
                    .font(.subheadline.bold().monospacedDigit())
                ProgressView(value: min(1, Double(engine.earned) / Double(engine.goal))).tint(.yellow)
            }
            VStack(alignment: .trailing) {
                Text("Cash").font(.caption).foregroundStyle(.secondary)
                Text(verbatim: "$\(engine.cash)")
                    .font(.title3.bold().monospacedDigit())
                    .foregroundStyle(Self.tint)
            }
            .frame(minWidth: 60, alignment: .trailing)
        }
        .lineLimit(1)
        .accessibilityElement(children: .combine)
    }

    private func field(_ engine: Engine, scale s: CGFloat) -> some View {
        TimelineView(.animation(paused: game.isPaused)) { timeline in
            Canvas { ctx, _ in
                game.fx.advance(to: timeline.date)
                var g = ctx
                g.scaleBy(x: s, y: s)
                DrumPainter(ctx: g, engine: engine, game: game).paint()
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .accessibilityElement()
        .accessibilityLabel("Drum")
        .accessibilityValue("\(plural(engine.coins.count, "coin")), \(plural(engine.pads, "pad"))")
    }

    // MARK: - Shop

    private func shop(_ engine: Engine) -> some View {
        HStack(spacing: 10) {
            ShopButton(title: "Add Pad", price: engine.padsFull ? "Max" : "$\(engine.padPrice)",
                       enabled: engine.canBuyPad, action: game.buyPad) {
                HStack(spacing: 3) {
                    HazardStripes().frame(width: 36, height: 9)
                    Image(systemName: "plus").font(.caption.bold())
                }
            }
            ShopButton(title: "Add Coin", price: engine.coinsFull ? "Full" : "$\(engine.coinPrice)",
                       enabled: engine.canBuyCoin, action: game.buyCoin) {
                HStack(spacing: 3) {
                    CoinIcon(kind: .copper, size: 24)
                    Image(systemName: "plus").font(.caption.bold())
                }
            }
            ShopButton(title: "Merge", price: engine.mergeKind == nil ? "No pair" : "$\(engine.mergePrice)",
                       enabled: engine.canMerge, action: game.merge) {
                let kind = engine.mergeKind ?? .copper
                HStack(spacing: 2) {
                    CoinIcon(kind: kind, size: 18)
                    CoinIcon(kind: kind, size: 18)
                    Image(systemName: "arrow.right").font(.caption2.bold())
                    CoinIcon(kind: kind.next ?? .gold, size: 20)
                }
            }
        }
    }

    // MARK: - Cards

    private func pauseCard(_ engine: Engine) -> some View {
        ZStack {
            Rectangle().fill(.background).ignoresSafeArea()
            VStack(spacing: 14) {
                Image(systemName: "pause.circle.fill").font(.system(size: 56)).foregroundStyle(Self.tint)
                Text("Paused").font(.largeTitle.bold())
                Text(summary(engine)).foregroundStyle(.secondary)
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

    private func endCard(_ engine: Engine) -> some View {
        VStack(spacing: 12) {
            if engine.isWon {
                CoinIcon(kind: .gold, size: 60)
                Text("Goal Reached!").font(.largeTitle.bold())
                Text("\(engine.difficulty.title) · \(clockText(engine.timeLeft)) to spare").foregroundStyle(.secondary)
            } else {
                Text("Time's Up").font(.largeTitle.bold())
                Text(verbatim: "$\(engine.earned) of $\(engine.goal) earned").font(.headline.monospacedDigit())
            }
            Button("Play Again") { game.newGame(engine.difficulty) }
                .buttonStyle(.borderedProminent)
                .tint(Self.tint)
            Button("Change Difficulty") { game.abandon() }
        }
        .padding(32)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 24))
        .shadow(radius: 20)
        .padding()
    }
}

/// One of the three things to buy: blue with a green price when it can be.
private struct ShopButton<Icon: View>: View {
    let title: String
    let price: String
    let enabled: Bool
    let action: () -> Void
    @ViewBuilder let icon: Icon

    var body: some View {
        Button(action: action) {
            VStack(spacing: 0) {
                Text(title)
                    .font(.footnote.bold())
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 5)
                    .background(Color(red: 0.08, green: 0.11, blue: 0.24).opacity(0.45))
                icon.frame(height: 36)
                Text(verbatim: price)
                    .font(.headline.monospacedDigit())
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                    .background(enabled ? CoinBounceView.tint : Color(white: 0.38), in: RoundedRectangle(cornerRadius: 7))
                    .padding([.horizontal, .bottom], 6)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .foregroundStyle(.white)
            .background(enabled ? Color(red: 0.5, green: 0.61, blue: 0.88) : Color(red: 0.49, green: 0.52, blue: 0.58))
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color(red: 0.11, green: 0.14, blue: 0.2), lineWidth: 2))
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title), \(price)")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { action() }
    }
}

private struct CoinIcon: View {
    let kind: CoinBounceEngine.Kind
    let size: CGFloat

    var body: some View {
        Canvas { ctx, area in
            var g = ctx
            let k = area.width / 2 / (kind.radius + 0.4)
            g.translateBy(x: area.width / 2, y: area.height / 2)
            g.scaleBy(x: k, y: k)
            DrumPainter.coinFace(g, kind, squash: 1)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

private struct HazardStripes: View {
    var body: some View {
        Canvas { ctx, size in
            DrumPainter.stripes(ctx, CGRect(origin: .zero, size: size), pitch: size.height * 1.8, color: DrumPainter.hazard)
        }
        .clipShape(RoundedRectangle(cornerRadius: 2))
        .accessibilityHidden(true)
    }
}

/// Draws one frame of the drum, in field units.
@MainActor
private struct DrumPainter {
    typealias Engine = CoinBounceEngine
    let ctx: GraphicsContext
    let engine: Engine
    let game: CoinBounceGame

    static let ink = Color(red: 0.11, green: 0.14, blue: 0.2)
    static let hazard = Color(red: 1, green: 0.78, blue: 0.13)
    private var time: Double { game.fx.time }

    func paint() {
        ctx.fill(Self.backPath, with: .linearGradient(
            Gradient(colors: [Color(red: 0.08, green: 0.13, blue: 0.25), Color(red: 0.17, green: 0.29, blue: 0.53), Color(red: 0.08, green: 0.13, blue: 0.25)]),
            startPoint: .zero, endPoint: CGPoint(x: Engine.width, y: 0)))
        ctx.fill(Self.panels, with: .color(.black.opacity(0.16)))
        ctx.stroke(Self.panels, with: .color(.black.opacity(0.4)), lineWidth: 0.4)
        ctx.fill(Self.rivets, with: .color(.white.opacity(0.2)))
        paintTrails()
        for c in engine.coins where c.state == .belt || c.state == .loose { paintCoin(c) }
        paintBelt()
        for pad in 0..<engine.pads { paintPad(pad) }
        for c in engine.coins where c.state == .drum { paintCoin(c) }
        paintDrum()
        paintMachine()
        game.fx.draw(in: ctx, unit: 1) { CGPoint(x: $0, y: $1) }
        paintPopups()
    }

    // MARK: - Things that never change

    private static let backPath = Path(CGRect(x: 0, y: 0, width: Engine.width, height: Engine.height))
    private static let panelRects = [
        CGRect(x: 60, y: 3, width: 34, height: 16), CGRect(x: 66, y: 68, width: 14, height: 15),
        CGRect(x: 18, y: 84, width: 14, height: 22), CGRect(x: 4, y: 112, width: 18, height: 20),
        CGRect(x: 80, y: 114, width: 16, height: 18), CGRect(x: 22, y: 3, width: 14, height: 7),
    ]
    private static let panels = Path { p in
        for r in panelRects { p.addRoundedRect(in: r, cornerSize: CGSize(width: 1, height: 1)) }
    }
    private static let rivets = Path { p in
        for r in panelRects.map({ $0.insetBy(dx: 1.6, dy: 1.6) }) {
            for x in [r.minX, r.maxX] {
                for y in [r.minY, r.maxY] { p.addEllipse(in: CGRect(x: x - 0.5, y: y - 0.5, width: 1, height: 1)) }
            }
        }
    }

    /// The drum's plates, just outside the line the Coins bounce off.
    private static let outer: [CGPoint] = Engine.drum.indices.map { i in
        let normals = [i - 1, i].filter(Engine.walls.indices.contains).map { Engine.walls[$0].n }
        let sx = normals.reduce(0) { $0 + $1.x }, sy = normals.reduce(0) { $0 + $1.y }
        let k = 6 * (normals.count == 1 ? 1 : 2 / (sx * sx + sy * sy))
        return CGPoint(x: Engine.drum[i].x - sx * k, y: Engine.drum[i].y - sy * k)
    }
    private static let inner = Engine.drum.map { CGPoint(x: $0.x, y: $0.y) }

    private func paintDrum() {
        for (i, wall) in Engine.walls.enumerated() {
            let corners = [Self.inner[i], Self.inner[i + 1], Self.outer[i + 1], Self.outer[i]]
            let plate = Path { p in
                p.addLines(corners)
                p.closeSubpath()
            }
            // Lit from above: faces turned up are brighter.
            let lit = 0.5 - wall.n.y * 0.12 + (i == 0 || i == 6 ? 0.22 : 0)
            ctx.fill(plate, with: .color(Color(red: lit * 0.88, green: lit * 0.96, blue: min(1, lit * 1.03))))
            ctx.stroke(plate, with: .color(Self.ink), style: StrokeStyle(lineWidth: 0.7, lineJoin: .round))
            var g = ctx
            g.translateBy(x: corners.reduce(0) { $0 + $1.x } / 4, y: corners.reduce(0) { $0 + $1.y } / 4)
            g.rotate(by: .radians(atan2(wall.b.y - wall.a.y, wall.b.x - wall.a.x)))
            let details = Path { p in
                if i.isMultiple(of: 2) {
                    for x in [-7.0, 7] { p.addEllipse(in: CGRect(x: x - 0.9, y: -0.9, width: 1.8, height: 1.8)) }
                } else {
                    for k in -2...2 { p.addRect(CGRect(x: Double(k) * 1.3 - 0.3, y: -1.5, width: 0.6, height: 3)) }
                }
            }
            g.fill(details, with: .color(Self.ink))
        }
        ctx.stroke(Path { $0.addLines(Self.inner) }, with: .color(Color(red: 0.84, green: 0.91, blue: 0.98).opacity(0.75)),
                   style: StrokeStyle(lineWidth: 1, lineJoin: .round))
    }

    private func paintMachine() {
        let top = Path(roundedRect: CGRect(x: 5, y: 10, width: 9, height: 9), cornerRadius: 1.2)
        ctx.fill(top, with: .color(Color(red: 0.34, green: 0.4, blue: 0.48)))
        ctx.stroke(top, with: .color(Self.ink), lineWidth: 0.6)
        let bolt = [(10.2, 11.5), (7.4, 15.0), (9.3, 15.0), (8.6, 17.8), (11.6, 14.0), (9.7, 14.0)].map { CGPoint(x: $0.0, y: $0.1) }
        ctx.fill(Path { $0.addLines(bolt) }, with: .color(Self.hazard))
        let box = Path(roundedRect: CGRect(x: 2.5, y: 18, width: 15, height: 15), cornerRadius: 1.4)
        ctx.fill(box, with: .color(Color(red: 0.54, green: 0.59, blue: 0.66)))
        ctx.stroke(box, with: .color(Self.ink), lineWidth: 0.6)
        ctx.fill(Path(CGRect(x: 3, y: 24.5, width: 14, height: 0.7)), with: .color(Color(red: 0.39, green: 0.45, blue: 0.54)))
        for (i, color) in [Color.red, Self.hazard, .green].enumerated() {
            ctx.fill(Path(ellipseIn: CGRect(x: 5.6 + Double(i) * 3.4, y: 20.5, width: 1.8, height: 1.8)), with: .color(color))
        }
        for k in 0..<5 {
            ctx.fill(Path(CGRect(x: 5.6 + Double(k) * 1.9, y: 26.8, width: 0.8, height: 4)), with: .color(Self.ink))
        }
        ctx.fill(Path(CGRect(x: 16.3, y: 22, width: 1.8, height: 10)), with: .color(Self.hazard))
    }

    // MARK: - Things that move

    private func paintBelt() {
        let y = Engine.Belt.y, x0 = 18.0, x1 = Engine.Belt.to
        let belt = Path(roundedRect: CGRect(x: x0 - 2, y: y, width: x1 - x0 + 2, height: 5), cornerRadius: 2.4)
        ctx.fill(belt, with: .color(Color(red: 0.22, green: 0.27, blue: 0.35)))
        var g = ctx
        g.clip(to: belt)
        let shift = (time * Engine.Belt.speed).truncatingRemainder(dividingBy: 4)
        let treads = Path { p in
            for x in stride(from: x0 - 4 + shift, to: x1 + 4, by: 4) {
                p.addRect(CGRect(x: x, y: y, width: 2, height: 1.1))
                p.addRect(CGRect(x: x1 + x0 - x, y: y + 3.9, width: 2, height: 1.1))
            }
        }
        g.fill(treads, with: .color(Color(red: 0.47, green: 0.53, blue: 0.61)))
        ctx.stroke(belt, with: .color(Self.ink), lineWidth: 0.6)
        for x in [23.0, 31, 39] {
            ctx.fill(Path(ellipseIn: CGRect(x: x - 0.6, y: y + 1.9, width: 1.2, height: 1.2)), with: .color(Self.hazard))
        }
    }

    private func paintPad(_ pad: Int) {
        let wall = Engine.walls[Engine.padWalls[pad]], a = wall.padA, b = wall.padB, r = Engine.padRadius
        let since = time - (game.padHits[pad] ?? -9), hit = since < 0.18
        // A hit pushes it in for a moment.
        let dip = hit ? sin(since / 0.18 * .pi) * 1.3 : 0, len = hypot(b.x - a.x, b.y - a.y)
        var g = ctx
        g.translateBy(x: (a.x + b.x) / 2 - wall.n.x * dip, y: (a.y + b.y) / 2 - wall.n.y * dip)
        g.rotate(by: .radians(atan2(b.y - a.y, b.x - a.x)))
        g.fill(Path(CGRect(x: -1.6, y: 0, width: 3.2, height: 2.6)), with: .color(Color(red: 0.17, green: 0.21, blue: 0.27)))
        let rect = CGRect(x: -len / 2 - r, y: -r, width: len + 2 * r, height: 2 * r)
        let bar = Path(roundedRect: rect, cornerRadius: 0.8)
        var inside = g
        inside.clip(to: bar)
        Self.stripes(inside, rect, pitch: 6, color: hit ? Self.hazard.lighter(0.6) : Self.hazard)
        g.stroke(bar, with: .color(Self.ink), lineWidth: 0.5)
    }

    static func stripes(_ g: GraphicsContext, _ rect: CGRect, pitch: CGFloat, color: Color) {
        g.fill(Path(rect), with: .color(Color(white: 0.14)))
        let slant = rect.height * 0.7
        let bars = Path { p in
            for x in stride(from: rect.minX - pitch, to: rect.maxX + pitch, by: pitch) {
                p.addLines([CGPoint(x: x, y: rect.maxY), CGPoint(x: x + pitch / 2, y: rect.maxY),
                            CGPoint(x: x + pitch / 2 + slant, y: rect.minY), CGPoint(x: x + slant, y: rect.minY)])
                p.closeSubpath()
            }
        }
        g.fill(bars, with: .color(color))
    }

    private func paintTrails() {
        for c in engine.coins {
            guard let trail = game.trails[c.id], trail.count > 1 else { continue }
            let color = CoinBounceGame.kindColors[c.kind.rawValue]
            for i in 1..<trail.count {
                let k = Double(i) / Double(trail.count)
                ctx.stroke(Path { $0.addLines([trail[i - 1], trail[i]]) }, with: .color(color.opacity(k * 0.4)),
                           style: StrokeStyle(lineWidth: k * 2, lineCap: .butt))
            }
        }
    }

    /// A Coin, tumbling once it's off the belt.
    private func paintCoin(_ c: Engine.Coin) {
        var g = ctx
        g.translateBy(x: c.x, y: c.y)
        var squash = 1.0
        if c.state != .belt {
            g.rotate(by: .radians(time * 1.6 + Double(c.id)))
            squash = max(0.28, abs(cos(time * 7 + Double(c.id) * 1.7)))
        }
        Self.coinFace(g, c.kind, squash: squash)
    }

    /// A Coin centered on the origin, narrowed by `squash` as it turns. Each
    /// kind has its own mark, so they can be told apart without the color.
    static func coinFace(_ g: GraphicsContext, _ kind: Engine.Kind, squash w: Double) {
        let r = kind.radius, color = CoinBounceGame.kindColors[kind.rawValue], rim = r * (1 - w) * 0.16
        func oval(_ x: Double, _ rx: Double, _ ry: Double) -> Path {
            Path(ellipseIn: CGRect(x: x - rx, y: -ry, width: rx * 2, height: ry * 2))
        }
        let outline = Color(red: 0.11, green: 0.08, blue: 0.06)
        g.fill(oval(rim, r * w, r), with: .color(color.darker(0.4)))
        g.stroke(oval(rim, r * w, r), with: .color(outline), lineWidth: 0.55)
        g.fill(oval(-rim, r * w, r), with: .color(color))
        g.stroke(oval(-rim, r * w, r), with: .color(outline), lineWidth: 0.55)
        g.stroke(oval(-rim, r * 0.7 * w, r * 0.7), with: .color(color.darker(0.3)), lineWidth: 0.5)
        let mark: Path
        if kind == .copper {
            mark = oval(0, r * 0.3, r * 0.3)
        } else { // More points for a rarer Coin.
            mark = starPath(center: .zero, outer: r * 0.48, inner: r * 0.21, points: kind == .gold ? 4 : kind.rawValue + 1)
        }
        g.fill(mark.applying(CGAffineTransform(scaleX: w, y: 1).concatenating(CGAffineTransform(translationX: -rim, y: 0))),
               with: .color(color.lighter(0.55)))
    }

    private func paintPopups() {
        for p in game.popups {
            let k = (time - p.born) / CoinBounceGame.Popup.life
            guard k < 1 else { continue }
            var g = ctx
            g.opacity = min(1, (1 - k) * 2)
            let at = CGPoint(x: p.x, y: p.y - k * 12)
            func label(_ color: Color) -> Text {
                Text(verbatim: p.text).font(.system(size: 4.4, weight: .black, design: .rounded)).foregroundStyle(color)
            }
            for (dx, dy) in [(-0.3, 0.0), (0.3, 0.0), (0.0, -0.3), (0.0, 0.3)] {
                g.draw(label(.black.opacity(0.7)), at: CGPoint(x: at.x + dx, y: at.y + dy))
            }
            g.draw(label(Color(red: 0.37, green: 0.91, blue: 0.48)), at: at)
        }
    }
}

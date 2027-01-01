import SwiftUI

struct CoinBounceView: View {
    typealias Engine = CoinBounceEngine

    @State private var game = CoinBounceGame()
    /// The shop shows the kinds of Pad to pick from.
    @State private var picksPad = false

    static let tint = Color(red: 0.95, green: 0.5, blue: 0.1)
    static let rules = """
        Earn \(money(Engine.goal)) as fast as you can. Your Best is your fastest time.

        • Coins drop into the drum. Every time one hits a pad it's thrown back up and pays you. Each kind pays three times the one before: copper $1, gold $3, emerald $9, then sapphire, ruby, diamond, opal and sunstone.
        • Add Coin drops in another, up to \(Engine.maxCoins). Every \(Engine.luckyEvery)th one is a lucky coin with a clover on it: it's always worth as much as your best coin.
        • Merge turns two coins of your lowest matching kind into one of the next.
        • Better Press makes every new coin one kind better, and brings old ones up to it.
        • Polish makes all your pads pay more.
        • Add Pad puts a pad on another wall, up to \(Engine.maxPads), and you choose its kind. Double pays twice. Spark lights the coin, so the next other pad it hits pays three times. Jackpot pays fifteen times on every tenth hit.

        Prices rise each time you buy, but spending never sets you back: everything you ever earned counts toward the goal.
        """

    static func money(_ n: Int) -> String { "$" + n.formatted() }
    /// Short enough for a button: $12.3K.
    static func price(_ n: Int) -> String {
        n < 10_000 ? money(n) : n < 1_000_000 ? "$\((Double(n) / 1000).formatted(.number.precision(.fractionLength(0...1))))K"
            : "$\((Double(n) / 1_000_000).formatted(.number.precision(.fractionLength(0...1))))M"
    }

    var body: some View {
        RunScreen(session: game.session, title: "Coin Bounce", tint: Self.tint, rules: Self.rules,
                  summary: { "\(Self.money($0.earned)) · \(clockText($0.seconds))" },
                  result: { ("You Made It!", "\(plural($0.coinsBought + Engine.startCoins, "coin")) · \(plural($0.merges, "merge"))") },
                  backdrop: AnyView(Cabinet()), isDarkScene: true,
                  onPlay: { game.session.play(Engine()) },
                  board: playing)
    }

    private func playing(_ engine: Engine) -> some View {
        VStack(spacing: 10) {
            header(engine)
            GeometryReader { geo in
                let s = min((geo.size.width - 16) / Engine.width, (geo.size.height - 16) / Engine.height)
                field(engine, scale: s)
                    .frame(width: Engine.width * s, height: Engine.height * s)
                    .padding(8)
                    .background { MarqueeFrame(time: { game.fx.time }, isPaused: game.session.isPaused) }
                    .frame(width: geo.size.width, height: geo.size.height)
            }
            shop(engine)
        }
        .padding(.horizontal, 12).padding(.bottom, 8)
        .sensoryFeedback(.impact(weight: .light), trigger: game.bought)
        .sensoryFeedback(.success, trigger: game.jackpots)
        .onAppear { picksPad = false }
    }

    private func header(_ engine: Engine) -> some View {
        VStack(spacing: 7) {
            HStack(alignment: .lastTextBaseline) {
                Text(verbatim: Self.money(engine.cash))
                    .font(.system(size: 34, weight: .heavy, design: .rounded).monospacedDigit())
                    .foregroundStyle(Color(red: 0.45, green: 0.95, blue: 0.5))
                    .accessibilityLabel("Cash \(Self.money(engine.cash))")
                Spacer()
                Label(clockText(engine.seconds), systemImage: "stopwatch")
                    .font(.system(.title3, design: .rounded, weight: .bold).monospacedDigit())
                if let best = game.session.fastest {
                    Label(clockText(best), systemImage: "crown.fill")
                        .font(.system(.subheadline, design: .rounded, weight: .bold).monospacedDigit())
                        .foregroundStyle(.orange)
                        .accessibilityLabel("Best \(clockText(best))")
                }
            }
            goalBar(engine)
        }
        .lineLimit(1).minimumScaleFactor(0.6)
    }

    /// Each light is ten times the one before, so the bar moves from the first
    /// dollar to the last.
    private func goalBar(_ engine: Engine) -> some View {
        let steps = 6, done = log10(Double(max(1, engine.earned)))
        return HStack(spacing: 4) {
            ForEach(0..<steps, id: \.self) { k in
                let filled = min(1, max(0, done - Double(k)))
                VStack(spacing: 2) {
                    Capsule().fill(.white.opacity(0.14)).frame(height: 9)
                        .overlay(alignment: .leading) {
                            GeometryReader { Capsule().fill(LinearGradient(colors: [.yellow, .orange], startPoint: .top, endPoint: .bottom)).frame(width: $0.size.width * filled) }
                        }
                    Text(verbatim: ["$10", "$100", "$1K", "$10K", "$100K", "$1M"][k])
                        .font(.system(size: 11, weight: .bold, design: .rounded))
                        .foregroundStyle(filled >= 1 ? .yellow : .white.opacity(0.6))
                }
            }
        }
        .accessibilityElement()
        .accessibilityLabel("Earned \(Self.money(engine.earned)) of \(Self.money(Engine.goal))")
    }

    private func field(_ engine: Engine, scale s: CGFloat) -> some View {
        TimelineView(.animation(paused: game.session.isPaused)) { timeline in
            Canvas { ctx, _ in
                game.fx.advance(to: timeline.date)
                var g = ctx
                g.scaleBy(x: s, y: s)
                DrumPainter(ctx: g, engine: engine, game: game).paint()
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .accessibilityElement()
        .accessibilityLabel("Drum")
        .accessibilityValue("\(plural(engine.coins.count, "coin")), \(plural(engine.pads.count, "pad"))")
    }

    // MARK: - Shop

    private func shop(_ engine: Engine) -> some View {
        VStack(spacing: 8) {
            if picksPad && !engine.padsFull {
                padChoices(engine)
            } else {
                HStack(spacing: 8) {
                    ShopButton(title: "Add Coin", price: engine.coinsFull ? "Full" : Self.price(engine.coinPrice), enabled: engine.canBuyCoin, action: game.buyCoin) {
                        CoinIcon(kind: engine.press, isLucky: (engine.coinsBought + 1).isMultiple(of: Engine.luckyEvery) && engine.coins.count(where: \.isLucky) < Engine.maxLucky, size: 28)
                    }
                    ShopButton(title: "Merge", price: engine.mergeKind == nil ? "No Pair" : Self.price(engine.mergePrice), enabled: engine.canMerge, action: game.merge) {
                        let kind = engine.mergeKind ?? engine.press
                        HStack(spacing: -7) {
                            CoinIcon(kind: kind, size: 22)
                            CoinIcon(kind: kind, size: 22)
                            Image(systemName: "arrow.right").font(.caption2.bold()).padding(.leading, 9)
                            CoinIcon(kind: kind.next ?? .gold, size: 26).padding(.leading, 9)
                        }
                    }
                }
                HStack(spacing: 8) {
                    ShopButton(title: "Add Pad", price: engine.padsFull ? "Max" : Self.price(engine.padPrice), enabled: engine.canBuyPad, action: { picksPad = true }) {
                        PadIcon(kind: .plain)
                    }
                    ShopButton(title: "Polish", price: engine.polishFull ? "Max" : Self.price(engine.polishPrice), enabled: engine.canPolish, action: game.polish) {
                        Image(systemName: "sparkles").font(.title3).foregroundStyle(.yellow)
                    }
                    ShopButton(title: "Better Press", price: engine.pressFull ? "Max" : Self.price(engine.pressPrice), enabled: engine.canPress, action: game.improvePress) {
                        CoinIcon(kind: engine.press.next ?? engine.press, size: 24)
                            .overlay(alignment: .topTrailing) { Image(systemName: "arrow.up.circle.fill").font(.caption2).foregroundStyle(.white, .green).offset(x: 5, y: -4) }
                    }
                }
            }
        }
        .frame(height: 148)
    }

    private func padChoices(_ engine: Engine) -> some View {
        VStack(spacing: 8) {
            HStack {
                Text("Pick a Pad · \(Self.price(engine.padPrice))").font(.system(.headline, design: .rounded, weight: .heavy))
                Spacer()
                Button("Cancel") { picksPad = false }.font(.system(.subheadline, design: .rounded, weight: .bold)).padding(6)
            }
            HStack(spacing: 8) {
                ForEach(Engine.PadKind.choices, id: \.self) { kind in
                    ShopButton(title: kind.title, price: ["Pays ×2", "Next ×3", "10th ×15"][Engine.PadKind.choices.firstIndex(of: kind)!], enabled: engine.canBuyPad, action: {
                        game.buyPad(kind)
                        picksPad = false
                    }) { PadIcon(kind: kind) }
                }
            }
        }
    }
}

/// The steel cabinet around the game.
private struct Cabinet: View {
    var body: some View {
        Canvas { ctx, size in
            ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .linearGradient(
                Gradient(colors: [Color(red: 0.2, green: 0.22, blue: 0.3), Color(red: 0.11, green: 0.12, blue: 0.18), Color(red: 0.17, green: 0.18, blue: 0.25)]),
                startPoint: .zero, endPoint: CGPoint(x: size.width, y: size.height)))
            // Brushed steel: fine lines, none quite alike.
            for y in stride(from: 0.0, to: size.height, by: 3) {
                let k = abs(sin(y * 12.9898) * 43758.5453).truncatingRemainder(dividingBy: 1)
                ctx.fill(Path(CGRect(x: 0, y: y, width: size.width, height: 1)), with: .color(.white.opacity(0.012 + k * 0.03)))
            }
        }
    }
}

/// Light bulbs chasing one another around the drum's window.
private struct MarqueeFrame: View {
    let time: () -> Double
    let isPaused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.periodic(from: .now, by: isPaused || reduceMotion ? 60 : 0.14)) { _ in
            Canvas { ctx, size in
                let box = CGRect(origin: .zero, size: size)
                let frame = Path(roundedRect: box, cornerRadius: 20)
                ctx.fill(frame, with: .linearGradient(Gradient(colors: [Color(red: 0.85, green: 0.3, blue: 0.16), Color(red: 0.55, green: 0.1, blue: 0.14)]),
                                                     startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
                ctx.stroke(Path(roundedRect: box.insetBy(dx: 0.75, dy: 0.75), cornerRadius: 19), with: .color(.white.opacity(0.35)), lineWidth: 1.5)
                let path = Path(roundedRect: box.insetBy(dx: 4, dy: 4), cornerRadius: 16)
                let length = (size.width + size.height) * 2 - 60, count = Int(length / 66) * 3, lit = Int(time() * 7)
                for k in 0..<count {
                    guard let at = path.trimmedPath(from: Double(k) / Double(count), to: min(1, (Double(k) + 0.02) / Double(count))).currentPoint else { continue }
                    let isOn = reduceMotion || (k + 300 - lit % 3) % 3 == 0
                    if isOn { ctx.fill(Path(ellipseIn: CGRect(x: at.x - 6, y: at.y - 6, width: 12, height: 12)), with: .color(.yellow.opacity(0.25))) }
                    ctx.fill(Path(ellipseIn: CGRect(x: at.x - 2.5, y: at.y - 2.5, width: 5, height: 5)), with: .color(isOn ? Color(red: 1, green: 0.95, blue: 0.65) : Color(red: 0.62, green: 0.36, blue: 0.1)))
                }
            }
        }
        .accessibilityHidden(true)
    }
}

/// A chunky arcade button: lit when it can be bought.
private struct ShopButton<Icon: View>: View {
    let title: String
    let price: String
    let enabled: Bool
    let action: () -> Void
    @ViewBuilder let icon: Icon

    var body: some View {
        Button(action: action) {
            VStack(spacing: 2) {
                Text(title).font(.system(.caption, design: .rounded, weight: .bold)).opacity(0.9)
                HStack(spacing: 7) {
                    icon.opacity(enabled ? 1 : 0.55)
                    Text(verbatim: price).font(.system(.headline, design: .rounded, weight: .heavy).monospacedDigit())
                }
                .frame(height: 30)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .padding(.horizontal, 6)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .buttonStyle(ArcadeButtonStyle(isLit: enabled))
        .disabled(!enabled)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title), \(price)")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { action() }
    }
}

private struct ArcadeButtonStyle: ButtonStyle {
    let isLit: Bool

    func makeBody(configuration: Configuration) -> some View {
        let face = isLit ? Color(red: 0.16, green: 0.5, blue: 0.88) : Color(red: 0.27, green: 0.29, blue: 0.37)
        let shape = RoundedRectangle(cornerRadius: 14), depth: CGFloat = 4, pressed = configuration.isPressed
        configuration.label
            .foregroundStyle(.white.opacity(isLit ? 1 : 0.65))
            .background { shape.fill(LinearGradient(colors: [face.lighter(0.18), face], startPoint: .top, endPoint: .bottom)) }
            .overlay { shape.strokeBorder(.white.opacity(isLit ? 0.4 : 0.12), lineWidth: 1.5) }
            .offset(y: pressed ? depth : 0)
            .padding(.bottom, depth)
            .background { shape.fill(face.darker(0.5)).padding(.top, depth) }
            .contentShape(Rectangle())
    }
}

private struct CoinIcon: View {
    let kind: CoinBounceEngine.Kind
    var isLucky = false
    let size: CGFloat

    var body: some View {
        Canvas { ctx, area in
            var g = ctx
            let k = area.width / 2 / (kind.radius + 0.4)
            g.translateBy(x: area.width / 2, y: area.height / 2)
            g.scaleBy(x: k, y: k)
            DrumPainter.coinFace(g, kind, isLucky: isLucky, squash: 1)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

private struct PadIcon: View {
    let kind: CoinBounceEngine.PadKind

    var body: some View {
        Canvas { ctx, size in
            var g = ctx
            g.translateBy(x: size.width / 2, y: size.height / 2)
            g.scaleBy(x: size.width / 26, y: size.width / 26)
            DrumPainter.padFace(g, CoinBounceEngine.Pad(kind: kind, hits: 6), length: 22, radius: 2.6, isHit: false)
        }
        .frame(width: 46, height: 16)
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
        for pad in engine.pads.indices { paintPad(pad) }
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
        Self.padFace(g, engine.pads[pad], length: len + 2 * r, radius: r, isHit: hit)
        for k in 0..<engine.polish { // A gem for every polish.
            g.fill(Path(ellipseIn: CGRect(x: (Double(k) - Double(engine.polish - 1) / 2) * 1.9 - 0.5, y: r + 0.4, width: 1, height: 1)), with: .color(.white.opacity(0.9)))
        }
    }

    /// A Pad seen from its front, centered on the origin. Each kind has its
    /// own mark as well as its color.
    static func padFace(_ g: GraphicsContext, _ pad: Engine.Pad, length: Double, radius r: Double, isHit: Bool) {
        let rect = CGRect(x: -length / 2, y: -r, width: length, height: 2 * r)
        let bar = Path(roundedRect: rect, cornerRadius: r * 0.6)
        func color(_ c: Color) -> Color { isHit ? c.lighter(0.6) : c }
        func glow(_ c: Color) {
            g.fill(Path(roundedRect: rect.insetBy(dx: -1.2, dy: -1.2), cornerRadius: r), with: .color(c.opacity(isHit ? 0.6 : 0.3)))
            g.fill(bar, with: .linearGradient(Gradient(colors: [color(c).lighter(0.25), color(c).darker(0.25)]), startPoint: CGPoint(x: 0, y: -r), endPoint: CGPoint(x: 0, y: r)))
        }
        switch pad.kind {
        case .plain:
            var inside = g
            inside.clip(to: bar)
            stripes(inside, rect, pitch: r * 4.3, color: color(hazard))
        case .double:
            glow(Color(red: 0.13, green: 0.6, blue: 0.95))
            for x in [-length * 0.3, 0, length * 0.3] {
                g.draw(Text("×2").font(.system(size: r * 1.7, weight: .black, design: .rounded)).foregroundStyle(.white), at: CGPoint(x: x, y: 0))
            }
        case .spark:
            glow(Color(red: 0.62, green: 0.3, blue: 0.95))
            for x in stride(from: -length * 0.36, through: length * 0.37, by: length * 0.18) {
                let bolt = [(0.35, -0.75), (-0.5, 0.15), (-0.05, 0.15), (-0.3, 0.8), (0.55, -0.15), (0.08, -0.15)].map { CGPoint(x: x + $0.0 * r, y: $0.1 * r) }
                g.fill(Path { $0.addLines(bolt) }, with: .color(.yellow))
            }
        case .jackpot:
            glow(Color(red: 0.85, green: 0.14, blue: 0.2))
            // One light comes on with every hit.
            for k in 0..<Engine.jackpotHits {
                let x = (Double(k) + 0.5) / Double(Engine.jackpotHits) * (length - r) - (length - r) / 2
                g.fill(Path(ellipseIn: CGRect(x: x - r * 0.45, y: -r * 0.45, width: r * 0.9, height: r * 0.9)),
                       with: .color(k < pad.hits || isHit ? Color(red: 1, green: 0.9, blue: 0.35) : .black.opacity(0.45)))
            }
        }
        g.stroke(bar, with: .color(ink), lineWidth: r * 0.35)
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
            let color = CoinBounceGame.kindColors[engine.kind(of: c).rawValue]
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
        if c.litBy != nil {
            g.fill(Path(ellipseIn: CGRect(x: -8, y: -8, width: 16, height: 16)),
                   with: .radialGradient(Gradient(colors: [Color(red: 0.85, green: 0.6, blue: 1), .clear]), center: .zero, startRadius: 2, endRadius: 8))
        }
        Self.coinFace(g, engine.kind(of: c), isLucky: c.isLucky, squash: squash)
    }

    /// A Coin centered on the origin, narrowed by `squash` as it turns. Each
    /// kind has its own mark, so they can be told apart without the color.
    static func coinFace(_ g: GraphicsContext, _ kind: Engine.Kind, isLucky: Bool = false, squash w: Double) {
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
        if isLucky { // A four-leaf clover.
            mark = Path { p in
                for (x, y) in [(-1.0, -1.0), (1, -1), (-1, 1), (1, 1)] { p.addEllipse(in: CGRect(x: (x * 0.24 - 0.24) * r, y: (y * 0.24 - 0.24) * r, width: r * 0.48, height: r * 0.48)) }
            }
        } else if kind == .copper {
            mark = oval(0, r * 0.3, r * 0.3)
        } else { // More points for a rarer Coin.
            mark = starPath(center: .zero, outer: r * 0.48, inner: r * 0.21, points: kind == .gold ? 4 : kind.rawValue + 1)
        }
        g.fill(mark.applying(CGAffineTransform(scaleX: w, y: 1).concatenating(CGAffineTransform(translationX: -rim, y: 0))),
               with: .color(isLucky ? Color(red: 0.05, green: 0.42, blue: 0.16) : color.lighter(0.55)))
    }

    private func paintPopups() {
        for p in game.popups {
            let k = (time - p.born) / CoinBounceGame.Popup.life
            guard k < 1 else { continue }
            var g = ctx
            g.opacity = min(1, (1 - k) * 2)
            let at = CGPoint(x: p.x, y: p.y - k * 12)
            func label(_ color: Color) -> Text {
                Text(verbatim: p.text).font(.system(size: p.isBig ? 7 : 4.4, weight: .black, design: .rounded)).foregroundStyle(color)
            }
            for (dx, dy) in [(-0.3, 0.0), (0.3, 0.0), (0.0, -0.3), (0.0, 0.3)] {
                g.draw(label(.black.opacity(0.7)), at: CGPoint(x: at.x + dx, y: at.y + dy))
            }
            g.draw(label(p.isBig ? Color(red: 1, green: 0.85, blue: 0.3) : Color(red: 0.37, green: 0.91, blue: 0.48)), at: at)
        }
    }
}

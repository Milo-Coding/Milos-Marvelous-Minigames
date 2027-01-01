import SwiftUI

struct MatchThreeView: View {
    @State private var game = MatchThreeGame()

    static let tint = Color(red: 0.56, green: 0.33, blue: 0.90)

    static let rules = """
        Swap two neighboring gems to line up three or more of a kind. They clear, and the gems above fall. If the fall makes another match, that's a Cascade, and each one multiplies its points.

        Each level has goals: reach a score, collect gems of certain kinds, or break the ice by clearing the gems frozen in it. Thick ice takes two clears. Meet every goal before you run out of moves. The more moves you have left, the more stars you earn.

        Bigger matches make Powerups. Four in a line makes a Row or Column Clearer, an L or T makes a Bomb, and five in a line makes a Color Clearer: swap that with any gem to clear its kind. Match a Powerup to set it off, or swap two together.

        Every fifth level is a Challenge with two goals at once.

        Unlimited has no goals and no move limit. Play it for as long as you like.
        """

    var body: some View {
        LevelScreen(session: game.session, title: "Match Three", tint: Self.tint, rules: Self.rules,
                    summary: { e in
                        e.isUnlimited ? "\(e.score.formatted()) points · \(plural(e.movesPlayed, "move"))"
                            : "\(e.goals.count { e.missing($0) == 0 })/\(e.goals.count) goals · \(plural(e.movesLeft, "move")) left"
                    },
                    result: { e in
                        e.isWon ? ("Goals Met!", "\(plural(e.movesLeft, "move")) left\(e.stars == 3 ? "" : " · 3 stars takes \(e.starLimits.three)")")
                            : ("Out of Moves", "\(e.goals.count { e.missing($0) == 0 })/\(e.goals.count) goals met")
                    },
                    isSettled: !game.isAnimating,
                    extra: PathExtra(title: "Unlimited", icon: "infinity", opens: .level(MatchThreeEngine.unlimitedLevel))) { playing($0) }
    }

    private func playing(_ engine: MatchThreeEngine) -> some View {
        VStack(spacing: 16) {
            if engine.isUnlimited { score(engine) } else { goals(engine) }
            Spacer(minLength: 0)
            MatchThreeBoardView(game: game)
                // Above the board, so it never hides a blast going off.
                .overlay(alignment: .top) {
                    if let callout = game.cascadeCallout {
                        CascadeCalloutView(multiplier: callout.multiplier)
                            .id(callout.id)
                            .transition(.scale(scale: 0.4).combined(with: .opacity))
                            .offset(y: -66)
                            .allowsHitTesting(false)
                    }
                }
            Spacer(minLength: 0)
        }
        .padding()
        .onAppear { game.showBoard() }
        .sensoryFeedback(.impact(weight: .light), trigger: game.shown.score)
        .sensoryFeedback(.error, trigger: game.rejectedSwap) { _, new in new != nil }
        .sensoryFeedback(trigger: game.cascadeCallout) { _, new in
            // Stronger buzz the longer the cascade runs.
            new.map { .impact(weight: .heavy, intensity: min(1, 0.4 + 0.15 * Double($0.multiplier))) }
        }
    }

    private func score(_ engine: MatchThreeEngine) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 0) {
                Text(game.shown.score.formatted())
                    .font(.system(.title, design: .rounded, weight: .bold).monospacedDigit())
                    .contentTransition(.numericText())
                Text("Score").font(.system(.subheadline, design: .rounded, weight: .semibold)).foregroundStyle(.secondary)
            }
            Spacer()
            Text(plural(engine.movesPlayed, "move"))
                .font(.system(.headline, design: .rounded).monospacedDigit())
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }

    private func goals(_ engine: MatchThreeEngine) -> some View {
        HStack(spacing: 14) {
            HStack(spacing: 10) {
                ForEach(engine.goals, id: \.self) { GoalView(goal: $0, missing: game.missing($0)) }
            }
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity, minHeight: 74)
            .background(Color(.systemBackground).opacity(0.7), in: RoundedRectangle(cornerRadius: 20))
            VStack(spacing: 0) {
                Text("\(engine.movesLeft)")
                    .font(.system(size: 34, weight: .heavy, design: .rounded).monospacedDigit())
                    .foregroundStyle(engine.movesLeft <= 3 ? .red : .primary)
                    .contentTransition(.numericText(countsDown: true))
                Text("Moves").font(.system(.caption, design: .rounded, weight: .semibold)).foregroundStyle(.secondary)
                StarRow(stars: engine.stars, size: 15)
            }
            .animation(.spring, value: engine.movesLeft)
            .accessibilityElement()
            .accessibilityLabel("\(engine.movesLeft) moves left, worth \(engine.stars) stars")
        }
    }
}

/// One Goal: what it's about, and how much is missing.
private struct GoalView: View {
    let goal: MatchThreeEngine.Goal
    let missing: Int

    var body: some View {
        VStack(spacing: 2) {
            icon.frame(width: 34, height: 34)
            Group {
                if missing == 0 {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                } else {
                    Text(missing.formatted()).contentTransition(.numericText(countsDown: true))
                }
            }
            .font(.system(.headline, design: .rounded, weight: .bold).monospacedDigit())
            .frame(height: 22)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement()
        .accessibilityLabel(name + (missing == 0 ? ", done" : ", \(missing) to go"))
    }

    @ViewBuilder private var icon: some View {
        switch goal {
        case .score: Image(systemName: "rosette").resizable().scaledToFit().foregroundStyle(MatchThreeView.tint)
        case let .collect(kind, _): ToyGem(kind: kind)
        case .ice: IceArt(layers: 1).padding(1)
        }
    }

    private var name: String {
        switch goal {
        case .score: "Points"
        case let .collect(kind, _): GemView.names[kind]
        case .ice: "Ice"
        }
    }
}

/// A frozen cell. Thick ice is whiter, with a second rim.
struct IceArt: View {
    let layers: Int

    var body: some View {
        let ice = Color(red: 0.62, green: 0.87, blue: 1)
        Canvas { ctx, size in
            let r = CGRect(origin: .zero, size: size).insetBy(dx: 1.5, dy: 1.5), corner = size.width * 0.18
            let block = Path(roundedRect: r, cornerRadius: corner)
            ctx.fill(block, with: .linearGradient(Gradient(colors: [.white.opacity(layers > 1 ? 0.75 : 0.45), ice.opacity(layers > 1 ? 0.7 : 0.45)]),
                                                  startPoint: r.origin, endPoint: CGPoint(x: r.maxX, y: r.maxY)))
            ctx.stroke(block, with: .color(layers > 1 ? .white : ice.darker(0.15)), lineWidth: 2)
            if layers > 1 { ctx.stroke(Path(roundedRect: r.insetBy(dx: 4, dy: 4), cornerRadius: corner * 0.7), with: .color(.white.opacity(0.9)), lineWidth: 1.5) }
            var shine = Path()
            for (x, y, l) in [(0.2, 0.42, 0.22), (0.2, 0.58, 0.38), (0.66, 0.86, 0.2)] {
                shine.move(to: CGPoint(x: size.width * x, y: size.height * y))
                shine.addLine(to: CGPoint(x: size.width * (x + l), y: size.height * (y - l)))
            }
            ctx.stroke(shine, with: .color(.white.opacity(0.85)), style: StrokeStyle(lineWidth: 2, lineCap: .round))
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

struct MatchThreeBoardView: View {
    let game: MatchThreeGame

    private static let size = MatchThreeEngine.size

    var body: some View {
        GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height) - 12
            let cs = side / CGFloat(Self.size)
            ZStack(alignment: .topLeading) {
                TrayArt()
                ForEach(placedGems, id: \.gem.id) { item in
                    GemView(gem: item.gem, isSelected: game.selected == item.index, isHinted: game.hint.map { $0.a == item.index || $0.b == item.index } ?? false)
                        .frame(width: cs, height: cs)
                        .contentShape(Rectangle())
                        .offset(x: CGFloat(item.index % Self.size) * cs, y: CGFloat(item.index / Self.size) * cs)
                        .transition(.asymmetric(
                            insertion: .offset(y: -cs * 2).combined(with: .opacity),
                            // Shrinks about its own cell; the offset doesn't move the default anchor.
                            removal: .scale(scale: 0.1, anchor: UnitPoint(x: CGFloat(item.index % Self.size) + 0.5, y: CGFloat(item.index / Self.size) + 0.5))
                                .combined(with: .opacity)
                        ))
                        // Without this, a cleared gem goes behind the board and is hidden.
                        .zIndex(1)
                        .onTapGesture { game.tap(item.index) }
                        .gesture(swipe(from: item.index, cellSize: cs))
                        .accessibilityElement()
                        .accessibilityLabel("\(GemView.name(of: item.gem)), row \(item.index / Self.size + 1), column \(item.index % Self.size + 1)\(frozen(item.index) ? ", frozen" : "")")
                        .accessibilityAddTraits(game.selected == item.index ? [.isButton, .isSelected] : .isButton)
                }
                ForEach(game.shown.ice.indices.filter(frozen), id: \.self) { i in
                    IceArt(layers: game.shown.ice[i])
                        .frame(width: cs, height: cs)
                        .offset(x: CGFloat(i % Self.size) * cs, y: CGFloat(i / Self.size) * cs)
                        .transition(.opacity)
                        .zIndex(1.5)
                }
                ForEach(game.blasts.sorted { $0.key < $1.key }, id: \.key) { index, special in
                    BlastView(special: special, index: index, cellSize: cs)
                        .transition(.opacity)
                        .zIndex(2)
                }
            }
            .frame(width: side, height: side)
            .clipShape(RoundedRectangle(cornerRadius: 16))
            .padding(6)
            .background(RoundedRectangle(cornerRadius: 22).fill(MatchThreeView.tint.darker(0.25)).shadow(color: .black.opacity(0.3), radius: 8, y: 5))
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .aspectRatio(1, contentMode: .fit)
    }

    private var placedGems: [(index: Int, gem: MatchThreeEngine.Gem)] {
        game.shown.cells.enumerated().compactMap { i, g in g.map { (i, $0) } }
    }

    private func frozen(_ i: Int) -> Bool { game.shown.ice.indices.contains(i) && game.shown.ice[i] > 0 }

    private func swipe(from index: Int, cellSize: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: cellSize * 0.3)
            .onEnded { value in
                let dx = value.translation.width, dy = value.translation.height
                let r = index / Self.size, c = index % Self.size
                let target: Int?
                if abs(dx) > abs(dy) {
                    target = dx > 0 ? (c < Self.size - 1 ? index + 1 : nil) : (c > 0 ? index - 1 : nil)
                } else {
                    target = dy > 0 ? (r < Self.size - 1 ? index + Self.size : nil) : (r > 0 ? index - Self.size : nil)
                }
                if let target { game.swap(index, target) }
            }
    }
}

/// The tray the gems sit in, one dimple per cell.
private struct TrayArt: View {
    var body: some View {
        Canvas { ctx, size in
            let n = MatchThreeEngine.size, cs = size.width / CGFloat(n)
            ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color(red: 0.20, green: 0.13, blue: 0.36)))
            for i in 0..<n * n where (i / n + i % n).isMultiple(of: 2) {
                ctx.fill(Path(CGRect(x: CGFloat(i % n) * cs, y: CGFloat(i / n) * cs, width: cs, height: cs)), with: .color(.white.opacity(0.07)))
            }
        }
        .accessibilityHidden(true)
    }
}

/// A glossy toy gem. Each kind has its own shape and color, so it is readable
/// without color.
struct ToyGem: View {
    let kind: Int

    var body: some View {
        let color = GemView.colors[kind]
        ZStack {
            symbol.foregroundStyle(color.darker(0.45)).offset(y: 2.5)
            symbol.foregroundStyle(LinearGradient(colors: [color.lighter(0.25), color, color.darker(0.15)], startPoint: .top, endPoint: .bottom))
            // A shine across the top, cut to the gem's shape.
            symbol.foregroundStyle(LinearGradient(stops: [.init(color: .white.opacity(0.75), location: 0.08), .init(color: .white.opacity(0.1), location: 0.42), .init(color: .clear, location: 0.43)],
                                                  startPoint: .top, endPoint: .bottom))
                .scaleEffect(0.78)
        }
    }

    private var symbol: some View { Image(systemName: GemView.symbols[kind]).resizable().scaledToFit() }
}

/// A gem on the board. Powerups add a marker on top (or, for the Color
/// Clearer, their own look).
struct GemView: View {
    let gem: MatchThreeEngine.Gem
    let isSelected: Bool
    var isHinted = false
    @State private var nudges = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let symbols = ["circle.fill", "diamond.fill", "triangle.fill", "square.fill", "hexagon.fill", "star.fill"]
    static let colors: [Color] = [
        Color(red: 0.93, green: 0.22, blue: 0.28), Color(red: 0.16, green: 0.50, blue: 0.98), Color(red: 0.22, green: 0.76, blue: 0.36),
        Color(red: 1.00, green: 0.82, blue: 0.16), Color(red: 0.72, green: 0.40, blue: 0.96), Color(red: 1.00, green: 0.55, blue: 0.14),
    ]
    static let names = ["Red circle", "Blue diamond", "Green triangle", "Yellow square", "Purple hexagon", "Orange star"]

    static func name(of gem: MatchThreeEngine.Gem) -> String {
        switch gem.special {
        case nil: names[gem.kind]
        case .rowClearer: "\(names[gem.kind]), row clearer"
        case .columnClearer: "\(names[gem.kind]), column clearer"
        case .bomb: "\(names[gem.kind]), bomb"
        case .colorClearer: "Color clearer"
        }
    }

    var body: some View {
        gemBody
            .shadow(color: .black.opacity(0.2), radius: 1, y: 1)
            .padding(6)
            .scaleEffect(isSelected ? 1.15 : nudges ? 1.14 : 1)
            .background {
                if isSelected {
                    RoundedRectangle(cornerRadius: 8).fill(.white.opacity(0.35))
                }
            }
            .animation(.spring(duration: 0.2), value: isSelected)
            .overlay {
                if isHinted { RoundedRectangle(cornerRadius: 9).strokeBorder(.white.opacity(0.8), lineWidth: 2).padding(1) }
            }
            .onChange(of: isHinted) { _, on in
                guard !reduceMotion else { return }
                withAnimation(on ? .easeInOut(duration: 0.45).repeatForever() : .default) { nudges = on }
            }
            .animation(.spring(duration: 0.35, bounce: 0.5), value: gem.special)
    }

    @ViewBuilder
    private var gemBody: some View {
        if gem.special == .colorClearer {
            Image(systemName: "sparkles")
                .resizable()
                .scaledToFit()
                .foregroundStyle(AngularGradient(colors: Self.colors + [Self.colors[0]], center: .center))
                .padding(2)
                .background(Circle().fill(.white.opacity(0.85)))
                .overlay(Circle().strokeBorder(AngularGradient(colors: Self.colors + [Self.colors[0]], center: .center), lineWidth: 2.5))
        } else {
            ToyGem(kind: gem.kind)
                .overlay { marker }
                .background {
                    if gem.special == .bomb {
                        Circle()
                            .strokeBorder(.white, lineWidth: 2.5)
                            .shadow(color: Self.colors[gem.kind], radius: 4)
                            .shadow(color: .white, radius: 2)
                            .padding(-5)
                    }
                }
        }
    }

    @ViewBuilder
    private var marker: some View {
        switch gem.special {
        case .rowClearer: markerSymbol("arrow.left.and.right")
        case .columnClearer: markerSymbol("arrow.up.and.down")
        case .bomb: markerSymbol("burst.fill")
        default: EmptyView()
        }
    }

    private func markerSymbol(_ name: String) -> some View {
        Image(systemName: name)
            .font(.system(size: 14, weight: .black))
            .foregroundStyle(.white)
            .shadow(color: .black.opacity(0.6), radius: 1)
    }
}

/// The flash of a powerup going off: a beam along its row or column, a
/// burst over a bomb's 3x3, or a ring for a color clearer.
struct BlastView: View {
    let special: MatchThreeEngine.Special
    let index: Int
    let cellSize: CGFloat

    @State private var grown = false
    private static let size = MatchThreeEngine.size

    var body: some View {
        let r = CGFloat(index / Self.size), c = CGFloat(index % Self.size)
        let board = cellSize * CGFloat(Self.size)
        Group {
            switch special {
            case .rowClearer:
                beam.frame(width: board, height: cellSize * 0.7)
                    .scaleEffect(x: grown ? 1 : 0.1, y: 1)
                    .offset(x: 0, y: r * cellSize + cellSize * 0.15)
            case .columnClearer:
                beam.frame(width: cellSize * 0.7, height: board)
                    .scaleEffect(x: 1, y: grown ? 1 : 0.1)
                    .offset(x: c * cellSize + cellSize * 0.15, y: 0)
            case .bomb:
                RoundedRectangle(cornerRadius: cellSize * 0.4)
                    .fill(RadialGradient(colors: [.white, .yellow, .orange.opacity(0)], center: .center,
                                         startRadius: 0, endRadius: cellSize * 1.6))
                    .frame(width: cellSize * 3, height: cellSize * 3)
                    .scaleEffect(grown ? 1 : 0.3)
                    .offset(x: (c - 1) * cellSize, y: (r - 1) * cellSize)
            case .colorClearer:
                Circle()
                    .strokeBorder(AngularGradient(colors: GemView.colors + [GemView.colors[0]], center: .center), lineWidth: 6)
                    .frame(width: cellSize * 3, height: cellSize * 3)
                    .scaleEffect(grown ? 1.2 : 0.3)
                    .offset(x: (c - 1) * cellSize, y: (r - 1) * cellSize)
            }
        }
        .opacity(grown ? 0.9 : 0.4)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onAppear { withAnimation(.easeOut(duration: 0.18)) { grown = true } }
    }

    private var beam: some View {
        Capsule().fill(LinearGradient(colors: [.white.opacity(0.2), .white, .yellow, .white, .white.opacity(0.2)],
                                      startPoint: .leading, endPoint: .trailing))
            .shadow(color: .yellow, radius: 8)
    }
}

/// Floating "Cascade ×N!" label over the board.
struct CascadeCalloutView: View {
    let multiplier: Int

    var body: some View {
        Text("Cascade ×\(multiplier)!")
            .font(.system(size: 30 + CGFloat(min(multiplier, 6)) * 3, weight: .heavy, design: .rounded))
            .foregroundStyle(.white)
            .padding(.horizontal, 18)
            .padding(.vertical, 8)
            .background(Capsule().fill(.orange.gradient))
            .shadow(radius: 8)
            .accessibilityHidden(true)
    }
}

#Preview {
    NavigationStack { MatchThreeView() }
}

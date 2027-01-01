import SwiftUI

struct GrillSortView: View {
    @State private var game = GrillSortGame()

    /// The coordinate space drags and Grill frames are measured in.
    static let board = "grillSortBoard"
    static let tint = Color(red: 0.93, green: 0.45, blue: 0.16)

    /// One food per kind.
    static let foods = ["🌭", "🍄", "🌽", "🍤", "🥩", "🥕", "🍗", "🧅", "🍢", "🫑", "🧀", "🍕", "🍍", "🍆", "🥦", "🐟"]
    static let foodNames = ["Hot dog", "Mushroom", "Corn", "Shrimp", "Steak", "Carrot", "Drumstick", "Onion",
                            "Skewer", "Pepper", "Cheese", "Pizza", "Pineapple", "Eggplant", "Broccoli", "Fish"]

    static let rules = """
        Tap a food, then tap another grill to move it there, or drag it across. Three of the same food on one grill are cooked and cleared, and an empty grill is refilled from the plate beneath it.

        A locked grill opens once the food on its tag has been cleared.

        Clear everything before time runs out. The more time you have left, the more stars you earn. Undo is free, but it doesn't bring back the time. Shuffle mixes up the food on every open grill, once per level.

        Every fifth level is a Challenge, where the plates are covered and you can't see what's coming.
        """

    var body: some View {
        LevelScreen(session: game.session, title: "Grill Sort", tint: Self.tint, rules: Self.rules,
                    summary: { "\($0.cleared)/\($0.totalTriples) cooked · \(clockText($0.timeLeft)) left" },
                    result: { $0.isWon ? ("All Cooked!", "\(clockText($0.timeLeft)) to spare") : ("Time's Up", "\($0.cleared)/\($0.totalTriples) cooked") },
                    pausesWhenLeft: true, backdrop: AnyView(NightMarketBackdrop()), isDarkScene: true) { playing($0) }
    }

    private func playing(_ engine: GrillSortEngine) -> some View {
        VStack(spacing: 14) {
            hud(engine)
            MarketAwning().padding(.horizontal, -16)
            Spacer(minLength: 0)
            grills(engine)
            Spacer(minLength: 0)
            if !engine.hasMove, !engine.isWon {
                Text("Every grill is full. Undo or shuffle.").font(.headline).foregroundStyle(.white)
            }
            HStack(spacing: 12) {
                Button { withAnimation(.spring(duration: 0.35)) { game.undo() } } label: { Label("Undo", systemImage: "arrow.uturn.backward") }
                    .disabled(!engine.canUndo)
                Button { withAnimation(.spring(duration: 0.35)) { game.shuffle() } } label: { Label("Shuffle", systemImage: "shuffle") }
                    .disabled(!engine.canShuffle)
            }
            .buttonStyle(ToyButtonStyle(kind: .plain))
            .environment(\.colorScheme, .dark)
        }
        .coordinateSpace(.named(Self.board))
        .overlay { draggedFood(engine) }
        .padding()
        .task { await game.runClock() }
        .sensoryFeedback(.success, trigger: engine.cleared)
        .sensoryFeedback(.selection, trigger: game.selected)
        .sensoryFeedback(.selection, trigger: game.drag?.spot)
    }

    private func hud(_ engine: GrillSortEngine) -> some View {
        VStack(spacing: 8) {
            HStack {
                Label(clockText(engine.timeLeft), systemImage: "flame.fill")
                    .foregroundStyle(engine.timeLeft < 20 ? Color(red: 1, green: 0.45, blue: 0.4) : .white)
                    .accessibilityLabel("\(Int(engine.timeLeft)) seconds left")
                Spacer()
                Text("\(engine.cleared)/\(engine.totalTriples)")
                    .contentTransition(.numericText())
                    .accessibilityLabel("\(engine.cleared) of \(engine.totalTriples) sets cooked")
            }
            .font(.system(.title, design: .rounded, weight: .bold).monospacedDigit())
            .foregroundStyle(.white)
            CharcoalBar(share: engine.timeLeft / engine.seconds, stars: engine.stars)
        }
    }

    private func grills(_ engine: GrillSortEngine) -> some View {
        let columns = engine.grills.count <= 4 ? 2 : 3
        let rows = stride(from: 0, to: engine.grills.count, by: columns).map { Array($0..<min(engine.grills.count, $0 + columns)) }
        return VStack(spacing: 14) {
            ForEach(rows, id: \.self) { row in
                HStack(spacing: 10) {
                    ForEach(row, id: \.self) { GrillView(game: game, engine: engine, index: $0) }
                    // Keeps a short last row's Grills as wide as the others.
                    ForEach(row.count..<columns, id: \.self) { _ in Color.clear.frame(height: 1) }
                }
            }
        }
    }

    /// The food under the finger while dragging.
    @ViewBuilder
    private func draggedFood(_ engine: GrillSortEngine) -> some View {
        if let d = game.drag, let kind = engine.item(at: d.spot) {
            Text(Self.foods[kind])
                .font(.system(size: 48))
                .shadow(color: .orange, radius: 8)
                .position(x: d.location.x, y: d.location.y - 24)
                .allowsHitTesting(false)
        }
    }
}

/// The time left as burning charcoal, with a star where each one is lost.
private struct CharcoalBar: View {
    let share: Double
    let stars: Int

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            Capsule().fill(.black.opacity(0.45))
            Capsule()
                .fill(LinearGradient(colors: [.yellow, .orange, .red], startPoint: .top, endPoint: .bottom))
                .frame(width: max(h, w * share))
                .shadow(color: .orange.opacity(0.8), radius: 6)
                .animation(.linear(duration: 0.2), value: share)
            ForEach([(GrillSortEngine.starShares.two, 2), (GrillSortEngine.starShares.three, 3)], id: \.1) { mark, n in
                Image(systemName: "star.fill")
                    .font(.system(size: 17, weight: .black))
                    .foregroundStyle(stars >= n ? .yellow : Color(white: 0.45))
                    .shadow(color: .black, radius: 1)
                    .position(x: w * mark, y: h / 2)
            }
        }
        .frame(height: 12)
        .accessibilityHidden(true)
    }
}

/// One Grill: three Spots over the coals, and the Plate Stack beneath.
struct GrillView: View {
    let game: GrillSortGame
    let engine: GrillSortEngine
    let index: Int
    @State private var width: CGFloat = 110

    private var grill: GrillSortEngine.Grill { engine.grills[index] }
    private var foodSize: CGFloat { min(46, width * 0.29) }

    var body: some View {
        let canDrop = (game.drag?.spot ?? game.selected).map { engine.canMove(from: $0, toGrill: index) } ?? false
        VStack(spacing: 5) {
            ZStack {
                CoalsArt()
                if let key = grill.lockKey {
                    lid(key: key).transition(.move(edge: .top).combined(with: .opacity))
                } else {
                    HStack(spacing: 0) {
                        ForEach(0..<GrillSortEngine.spotsPerGrill, id: \.self) { i in spot(i) }
                    }
                    .padding(.horizontal, 4)
                }
            }
            .frame(height: 68)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(GrillSortView.board)) } action: {
                game.grillFrames[index] = $0
                width = $0.width
            }
            .overlay {
                RoundedRectangle(cornerRadius: 14).strokeBorder(canDrop ? Color.yellow : .clear, lineWidth: 3)
            }
            .overlay {
                if engine.lastClear == index, let kind = engine.lastClearKind {
                    CookedBurst(food: GrillSortView.foods[kind]).id(engine.cleared)
                }
            }
            .contentShape(Rectangle())
            .onTapGesture { withAnimation(.spring(duration: 0.3)) { game.tapGrill(index) } }
            plates
        }
        .animation(.spring(duration: 0.3), value: grill)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Grill \(index + 1)")
    }

    private func spot(_ i: Int) -> some View {
        let s = GrillSortEngine.Spot(grill: index, index: i)
        let kind = grill.spots[i]
        let isSelected = game.selected == s
        return ZStack {
            if let kind {
                Text(GrillSortView.foods[kind])
                    .font(.system(size: foodSize))
                    .scaleEffect(isSelected ? 1.25 : 1)
                    .offset(y: isSelected ? -10 : 0)
                    .shadow(color: isSelected ? .yellow : .black.opacity(0.5), radius: isSelected ? 6 : 2, y: isSelected ? 0 : 2)
                    .transition(.scale.combined(with: .opacity))
            }
        }
        .opacity(game.drag?.spot == s ? 0 : 1)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        .onTapGesture { withAnimation(.spring(duration: 0.3)) { game.tap(s) } }
        .gesture(dragGesture(s))
        .accessibilityElement()
        .accessibilityLabel(kind.map { GrillSortView.foodNames[$0] } ?? "Empty spot")
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }

    private func dragGesture(_ s: GrillSortEngine.Spot) -> some Gesture {
        DragGesture(minimumDistance: 6, coordinateSpace: .named(GrillSortView.board))
            .onChanged { v in game.dragChanged(s, start: v.startLocation, location: v.location) }
            .onEnded { v in
                guard let d = game.drag, d.spot == s else { return }
                if withAnimation(.spring(duration: 0.3), { game.dragEnded(at: v.location) }) { return }
                // Not allowed here: spring back, then let go.
                withAnimation(.spring(duration: 0.25)) { game.drag?.location = d.start }
                Task {
                    try? await Task.sleep(for: .milliseconds(250))
                    if game.drag?.spot == s { game.drag = nil }
                }
            }
    }

    private func lid(key: Int) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "lock.fill").foregroundStyle(.black.opacity(0.55))
            Text(GrillSortView.foods[key])
                .font(.system(size: 26))
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(RoundedRectangle(cornerRadius: 6).fill(Color(red: 1, green: 0.96, blue: 0.86)).shadow(radius: 1, y: 1))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            RoundedRectangle(cornerRadius: 14)
                .fill(LinearGradient(colors: [Color(white: 0.78), Color(white: 0.5), Color(white: 0.62)], startPoint: .top, endPoint: .bottom))
                .overlay(alignment: .top) { Capsule().fill(Color(white: 0.3)).frame(width: 30, height: 6).offset(y: -4) }
        }
        .accessibilityElement()
        .accessibilityLabel("Locked until \(GrillSortView.foodNames[key]) is cleared")
    }

    /// The next plate's food, small, with a count of plates still below.
    private var plates: some View {
        ZStack {
            if let next = grill.plates.first {
                Ellipse().fill(Color(white: 0.72)).offset(y: 3)
                Ellipse().fill(Color(white: 0.96))
                Ellipse().strokeBorder(Color(red: 0.35, green: 0.5, blue: 0.75).opacity(0.5), lineWidth: 1.5).padding(3)
                if engine.coversPlates {
                    ClocheArt().frame(width: 46, height: 22).offset(y: -4)
                } else {
                    HStack(spacing: 1) {
                        ForEach(next.indices, id: \.self) { i in Text(GrillSortView.foods[next[i]]).font(.system(size: 15)) }
                    }
                    .offset(y: -2)
                }
            }
        }
        .frame(width: min(84, width * 0.8), height: 24)
        .overlay(alignment: .trailing) {
            if grill.plates.count > 1 {
                Text("×\(grill.plates.count)")
                    .font(.system(.caption2, design: .rounded, weight: .heavy))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 5).padding(.vertical, 1)
                    .background(Capsule().fill(GrillSortView.tint.darker(0.25)))
                    .offset(x: 12, y: 8)
            }
        }
        .accessibilityElement()
        .accessibilityLabel(grill.plates.isEmpty ? "No plates left" : "\(grill.plates.count) plates waiting" + (engine.coversPlates ? ", covered" : ""))
    }
}

/// Glowing coals under a steel grate.
private struct CoalsArt: View {
    var body: some View {
        Canvas { ctx, size in
            let box = Path(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: 14)
            ctx.fill(box, with: .linearGradient(Gradient(colors: [Color(white: 0.34), Color(white: 0.12)]), startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
            let bed = Path(roundedRect: CGRect(origin: .zero, size: size).insetBy(dx: 5, dy: 5), cornerRadius: 10)
            ctx.fill(bed, with: .color(Color(red: 0.16, green: 0.05, blue: 0.03)))
            ctx.clip(to: bed)
            // Coals in two rows, some glowing more than others.
            for i in 0..<18 {
                let x = (CGFloat(i % 9) + (i < 9 ? 0.2 : 0.7)) / 9 * size.width, y = size.height * (i < 9 ? 0.4 : 0.75)
                let r = size.width / 15, glow = [0.9, 0.35, 0.6, 0.2, 0.75][i * 7 % 5]
                ctx.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r * 0.8, width: r * 2, height: r * 1.6)),
                         with: .radialGradient(Gradient(colors: [Color(red: 1, green: 0.5, blue: 0.1).opacity(glow), Color(red: 0.5, green: 0.08, blue: 0.02).opacity(0.9)]),
                                               center: CGPoint(x: x, y: y), startRadius: 0, endRadius: r * 1.2))
            }
            var bars = Path()
            for i in 1..<10 {
                let x = size.width * CGFloat(i) / 10
                bars.move(to: CGPoint(x: x, y: 0)); bars.addLine(to: CGPoint(x: x, y: size.height))
            }
            ctx.stroke(bars, with: .color(Color(white: 0.55).opacity(0.75)), lineWidth: 2)
        }
        .shadow(color: .orange.opacity(0.35), radius: 8)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// A dish cover, for plates that can't be seen.
private struct ClocheArt: View {
    var body: some View {
        Canvas { ctx, size in
            var dome = Path()
            dome.addArc(center: CGPoint(x: size.width / 2, y: size.height), radius: size.height - 3, startAngle: .degrees(180), endAngle: .degrees(0), clockwise: false)
            dome.closeSubpath()
            let wide = dome.applying(CGAffineTransform(translationX: size.width / 2, y: 0).scaledBy(x: 1.1, y: 1).translatedBy(x: -size.width / 2, y: 0))
            ctx.fill(wide, with: .linearGradient(Gradient(colors: [Color(white: 0.95), Color(white: 0.6)]), startPoint: .zero, endPoint: CGPoint(x: size.width, y: size.height)))
            ctx.stroke(wide, with: .color(Color(white: 0.4)), lineWidth: 1)
            ctx.fill(Path(ellipseIn: CGRect(x: size.width / 2 - 3, y: 0, width: 6, height: 5)), with: .color(Color(white: 0.45)))
        }
        .accessibilityHidden(true)
    }
}

/// A finished set rising off its Grill.
private struct CookedBurst: View {
    let food: String
    @State private var gone = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            Circle().fill(RadialGradient(colors: [.yellow.opacity(0.9), .orange.opacity(0)], center: .center, startRadius: 2, endRadius: 44))
                .frame(width: 88, height: 88)
                .scaleEffect(gone ? 1.3 : 0.4)
            HStack(spacing: 0) { ForEach(0..<3, id: \.self) { _ in Text(food) } }
                .font(.system(size: 30))
                .scaleEffect(gone ? 1.25 : 0.9)
                .offset(y: gone && !reduceMotion ? -46 : 0)
        }
        .opacity(gone ? 0 : 1)
        .onAppear { withAnimation(.easeOut(duration: 0.8)) { gone = true } }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// The stall's striped awning, with lanterns hung from it.
private struct MarketAwning: View {
    var body: some View {
        Canvas { ctx, size in
            let n = 11, w = size.width / CGFloat(n), edge: CGFloat = 24
            for i in 0..<n {
                let color = i.isMultiple(of: 2) ? Color(red: 0.80, green: 0.22, blue: 0.20) : Color(red: 0.97, green: 0.91, blue: 0.80)
                let x = CGFloat(i) * w
                var flap = Path(CGRect(x: x, y: 0, width: w + 0.5, height: edge))
                flap.addEllipse(in: CGRect(x: x, y: edge - w * 0.3, width: w, height: w * 0.6))
                ctx.fill(flap, with: .color(color))
            }
            ctx.fill(Path(CGRect(x: 0, y: 0, width: size.width, height: edge)),
                     with: .linearGradient(Gradient(colors: [.black.opacity(0.35), .clear]), startPoint: .zero, endPoint: CGPoint(x: 0, y: edge)))
            for i in 0..<5 {
                let p = CGPoint(x: size.width * (CGFloat(i) + 0.5) / 5, y: edge + 24)
                ctx.fill(Path(ellipseIn: CGRect(x: p.x - 30, y: p.y - 30, width: 60, height: 60)),
                         with: .radialGradient(Gradient(colors: [.orange.opacity(0.5), .clear]), center: p, startRadius: 4, endRadius: 30))
                ctx.fill(Path(CGRect(x: p.x - 0.75, y: edge, width: 1.5, height: 14)), with: .color(.black.opacity(0.6)))
                ctx.fill(Path(ellipseIn: CGRect(x: p.x - 12, y: p.y - 10, width: 24, height: 20)),
                         with: .radialGradient(Gradient(colors: [Color(red: 1, green: 0.9, blue: 0.55), Color(red: 0.93, green: 0.35, blue: 0.15)]), center: p, startRadius: 0, endRadius: 14))
                ctx.fill(Path(CGRect(x: p.x - 5, y: p.y - 12, width: 10, height: 3)), with: .color(Color(white: 0.15)))
                ctx.fill(Path(CGRect(x: p.x - 5, y: p.y + 9, width: 10, height: 3)), with: .color(Color(white: 0.15)))
            }
        }
        .frame(height: 80)
        .padding(.bottom, -14)
        .accessibilityHidden(true)
    }
}

/// A market street at night. The same in light and dark mode: it's always
/// evening here.
private struct NightMarketBackdrop: View {
    var body: some View {
        Canvas { ctx, size in
            ctx.fill(Path(CGRect(origin: .zero, size: size)),
                     with: .linearGradient(Gradient(colors: [Color(red: 0.07, green: 0.06, blue: 0.18), Color(red: 0.22, green: 0.11, blue: 0.22), Color(red: 0.30, green: 0.15, blue: 0.12)]),
                                           startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
            var rng = SeededGenerator(seed: 11)
            for _ in 0..<40 {
                let p = CGPoint(x: .random(in: 0...size.width, using: &rng), y: .random(in: 0...size.height * 0.22, using: &rng))
                ctx.fill(Path(ellipseIn: CGRect(x: p.x, y: p.y, width: 1.6, height: 1.6)), with: .color(.white.opacity(.random(in: 0.2...0.8, using: &rng))))
            }
            // Lights of the stalls behind, out of focus.
            for _ in 0..<16 {
                let p = CGPoint(x: .random(in: 0...size.width, using: &rng), y: .random(in: size.height * 0.28...size.height, using: &rng))
                let r = CGFloat.random(in: 12...34, using: &rng)
                let c = [Color.orange, .yellow, .pink, .red].randomElement(using: &rng)!
                ctx.fill(Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)), with: .color(c.opacity(0.09)))
            }
        }
        .accessibilityHidden(true)
    }
}

#Preview {
    NavigationStack { GrillSortView() }
}

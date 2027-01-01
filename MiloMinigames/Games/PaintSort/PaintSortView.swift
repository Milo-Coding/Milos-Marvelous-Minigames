import SwiftUI

struct PaintSortView: View {
    @State private var game = PaintSortGame()

    /// The coordinate space vial frames are measured in.
    static let board = "paintSortBoard"

    /// One paint per color index.
    static let paints: [Color] = [
        Color(red: 0.90, green: 0.18, blue: 0.20), Color(red: 1.00, green: 0.55, blue: 0.10),
        Color(red: 0.98, green: 0.84, blue: 0.15), Color(red: 0.55, green: 0.85, blue: 0.20),
        Color(red: 0.08, green: 0.50, blue: 0.25), Color(red: 0.25, green: 0.82, blue: 0.90),
        Color(red: 0.15, green: 0.42, blue: 0.95), Color(red: 0.20, green: 0.15, blue: 0.55),
        Color(red: 0.62, green: 0.30, blue: 0.85), Color(red: 0.98, green: 0.50, blue: 0.75),
        Color(red: 0.50, green: 0.30, blue: 0.15), Color(red: 0.55, green: 0.55, blue: 0.58),
    ]

    static let tint = Color(red: 0.86, green: 0.30, blue: 0.55)

    static let rules = """
        Tap a vial, then tap another to pour into it. Paint only pours onto the same color or into an empty vial, and a vial holds 4 layers. Sort every color into its own vial.

        Later on, some layers start hidden. A hidden layer shows once it reaches the top, and stays shown.

        Fewer pours earn more stars. Undo is free, but the pours you take back still count.

        Every fifth level is a Challenge, where you only see the top of every vial.
        """

    var body: some View {
        LevelScreen(session: game.session, title: "Paint Sort", tint: Self.tint, rules: Self.rules,
                    summary: { "\($0.sortedVials)/\($0.colorCount) sorted · \($0.moveCount) pour\($0.moveCount == 1 ? "" : "s")" },
                    result: { ("All Sorted!", "\($0.moveCount) pours\($0.stars == 3 ? "" : " · 3 stars takes \($0.starLimits.three)")") },
                    isSettled: game.pour == nil, hasColorMarks: true) { playing($0) }
    }

    private func playing(_ engine: PaintSortEngine) -> some View {
        VStack(spacing: 16) {
            HStack {
                VStack(alignment: .leading, spacing: 0) {
                    Text("\(engine.sortedVials)/\(engine.colorCount)")
                        .font(.system(.title, design: .rounded, weight: .bold).monospacedDigit())
                        .contentTransition(.numericText())
                    Text("Sorted").font(.system(.subheadline, design: .rounded, weight: .semibold)).foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
                Spacer()
                MoveStars(label: "Pours", count: engine.moveCount, stars: engine.stars, limits: engine.starLimits)
            }

            Spacer(minLength: 0)
            vialRows(engine)
                .coordinateSpace(.named(Self.board))
                .overlay { pouringVial(engine) }
            Spacer(minLength: 0)

            VStack(spacing: 10) {
                if engine.isStuck && game.pour == nil {
                    Text("No pours left. Undo a few, or start over.").font(.headline).transition(.opacity)
                }
                HStack(spacing: 12) {
                    Button { withAnimation(.spring(duration: 0.3)) { game.undo() } } label: { Label("Undo", systemImage: "arrow.uturn.backward") }
                        .disabled(!engine.canUndo || game.pour != nil)
                    Button { withAnimation(.spring(duration: 0.3)) { game.session.restart() } } label: { Label("Restart", systemImage: "arrow.counterclockwise") }
                        .disabled(!engine.hasStarted)
                }
                .buttonStyle(ToyButtonStyle(tint: Self.tint, kind: engine.isStuck ? .main : .plain))
            }
        }
        .padding()
        .sensoryFeedback(.selection, trigger: game.selected)
        .sensoryFeedback(.success, trigger: engine.sortedVials)
    }

    /// Vials in one row, or two when there are more than 7.
    private func vialRows(_ engine: PaintSortEngine) -> some View {
        let n = engine.vials.count
        let perRow = n <= 7 ? n : (n + 1) / 2
        let rows = stride(from: 0, to: n, by: perRow).map { Array($0..<min(n, $0 + perRow)) }
        return VStack(spacing: 34) {
            ForEach(rows, id: \.self) { row in
                HStack(spacing: 7) {
                    ForEach(row, id: \.self) { i in vial(i, engine: engine) }
                }
                // Every row stands on a wooden shelf.
                .padding(.horizontal, 10)
                .background(alignment: .bottom) { ShelfArt().frame(height: 20).offset(y: 13) }
            }
        }
        .padding(.top, 20)
    }

    private func vial(_ i: Int, engine: PaintSortEngine) -> some View {
        let isSelected = game.selected == i && game.pour == nil
        return VialView(layers: engine.vials[i], hidden: engine.hidden[i], highlighted: isSelected)
            .offset(y: isSelected ? -18 : 0)
            .opacity(game.pour?.from == i ? 0 : 1)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(Self.board)) } action: { game.vialFrames[i] = $0 }
            .contentShape(Rectangle())
            .onTapGesture { withAnimation(.spring(duration: 0.25)) { game.tap(i) } }
            .animation(.spring(duration: 0.25), value: isSelected)
            .accessibilityElement()
            .accessibilityLabel("Vial \(i + 1), \(engine.vials[i].isEmpty ? "empty" : "\(engine.vials[i].count) layers")")
            .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }

    /// The source vial while it flies over the target, tilts and pours.
    @ViewBuilder
    private func pouringVial(_ engine: PaintSortEngine) -> some View {
        if let p = game.pour, let from = game.vialFrames[p.from], let to = game.vialFrames[p.to] {
            let dir: CGFloat = to.midX >= from.midX ? 1 : -1
            let over = CGPoint(x: to.midX - dir * from.width * 0.75, y: to.minY - from.height * 0.32)
            let center: CGPoint = switch p.phase {
            case .lifted: CGPoint(x: from.midX, y: from.midY - 18)
            case .over, .flowing: over
            case .returning: CGPoint(x: from.midX, y: from.midY)
            }
            let angle: Double = switch p.phase {
            case .lifted, .returning: 0
            case .over: dir * 65
            case .flowing: dir * 82
            }
            ZStack {
                if p.phase == .flowing {
                    Capsule()
                        .fill(Self.paints[p.color])
                        .frame(width: 6, height: from.height * 0.45)
                        .position(x: to.midX, y: to.minY - from.height * 0.05)
                        .transition(.opacity)
                }
                VialView(layers: engine.vials[p.from], hidden: engine.hidden[p.from], highlighted: false)
                    .frame(width: from.width, height: from.height)
                    .rotationEffect(.degrees(angle))
                    .position(center)
            }
            .allowsHitTesting(false)
        }
    }
}

/// A glass vial with its paint layers, bottom first.
struct VialView: View {
    let layers: [Int]
    /// How many bottom layers can't be seen yet.
    var hidden = 0
    let highlighted: Bool

    static let layerHeight: CGFloat = 34
    static let width: CGFloat = 44
    @AppStorage(ColorMark.settingKey) private var showsMarks = ColorMark.isOnByDefault

    private var tube: UnevenRoundedRectangle {
        UnevenRoundedRectangle(topLeadingRadius: 4, bottomLeadingRadius: Self.width / 2,
                               bottomTrailingRadius: Self.width / 2, topTrailingRadius: 4)
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            tube.fill(Color.secondary.opacity(0.12))
            VStack(spacing: 0) {
                ForEach(Array(layers.enumerated().reversed()), id: \.offset) { i, color in
                    let isHidden = i < hidden
                    // Flat color so layers of one color read as one block.
                    Rectangle()
                        .fill(isHidden ? Color(white: 0.42) : PaintSortView.paints[color % PaintSortView.paints.count])
                        .overlay {
                            if isHidden || showsMarks {
                                Image(systemName: isHidden ? "questionmark" : ColorMark.symbol(color))
                                    .font(.system(size: 14, weight: .heavy))
                                    .foregroundStyle(.white.opacity(isHidden ? 0.6 : 0.85))
                                    .shadow(color: .black.opacity(0.35), radius: 0, y: 1)
                            }
                        }
                        .frame(height: Self.layerHeight)
                        .transition(.opacity)
                }
            }
            // One glassy sheen across the whole vial, not per layer.
            .overlay {
                LinearGradient(stops: [.init(color: .white.opacity(0.28), location: 0),
                                       .init(color: .white.opacity(0.05), location: 0.35),
                                       .init(color: .black.opacity(0.12), location: 1)],
                               startPoint: .leading, endPoint: .trailing)
            }
            .clipShape(tube)
            tube.strokeBorder(highlighted ? PaintSortView.tint : Color.secondary.opacity(0.6), lineWidth: highlighted ? 3 : 2)
        }
        .frame(width: Self.width, height: Self.layerHeight * CGFloat(PaintSortEngine.capacity) + 14)
    }
}

/// A wooden shelf seen from the front.
struct ShelfArt: View {
    var body: some View {
        let wood = Color(red: 0.72, green: 0.50, blue: 0.30)
        VStack(spacing: 0) {
            RoundedRectangle(cornerRadius: 3).fill(wood.lighter(0.2)).frame(height: 6)
            UnevenRoundedRectangle(bottomLeadingRadius: 4, bottomTrailingRadius: 4)
                .fill(LinearGradient(colors: [wood, wood.darker(0.25)], startPoint: .top, endPoint: .bottom))
        }
        .shadow(color: .black.opacity(0.25), radius: 4, y: 4)
        .accessibilityHidden(true)
    }
}

#Preview {
    NavigationStack { PaintSortView() }
}

import SwiftUI

struct StackFallView: View {
    typealias Engine = StackFallEngine

    @State private var game = StackFallGame()
    @AppStorage("stackFall.speed") private var speed = 1
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let tint = Color(red: 0.05, green: 0.58, blue: 0.66)

    /// Each piece kind's color in `BlockCellView.palette`.
    static func color(_ kind: Engine.Kind) -> Color {
        let index: Int = switch kind {
        case .i: 4
        case .o: 2
        case .t: 8
        case .s: 3
        case .z: 0
        case .j: 6
        case .l: 1
        }
        return BlockCellView.color(index)
    }

    static let rules = """
        Pieces fall into the well. Fill a whole row and it clears.

        • Drag sideways to move, tap to turn, drag down to drop faster, or flick down to drop at once.
        • Hold keeps one piece for later.
        • Every 10 rows the pieces fall a level faster, and every clear pays more.
        • Clearing several rows at once pays far more than one by one.
        • The game ends when a new piece has no room.

        You can start at a higher speed. It all counts toward the same Best.
        """

    var body: some View {
        RunScreen(session: game.session, title: "Stack Fall", tint: Self.tint, rules: Self.rules,
                  summary: { "Score \($0.score.formatted()) · Level \($0.level)" },
                  result: { ("Stacked Up!", "Level \($0.level) · \(plural($0.lines, "row"))") },
                  isSettled: game.flash == nil, backdrop: AnyView(ToyRoomBackdrop(tint: Self.tint)),
                  onPlay: { game.session.play(Engine(startLevel: speed)) },
                  options: { SpeedPicker(speed: $speed, tint: Self.tint) },
                  board: playing)
    }

    private func playing(_ engine: Engine) -> some View {
        VStack(spacing: 12) {
            RunHeader(score: engine.score, best: game.session.shownBest, stats: [("Level", "\(engine.level)"), ("Rows", "\(engine.lines)")])
            GeometryReader { geo in
                let side: CGFloat = 76
                let cell = floor(min((geo.size.width - side - 28) / CGFloat(Engine.columns),
                                     (geo.size.height - 16) / CGFloat(Engine.rows)))
                HStack(alignment: .top, spacing: 12) {
                    well(engine, cell: cell).padding(8)
                        .background {
                            // The toy's plastic frame.
                            RoundedRectangle(cornerRadius: 16).fill(Self.tint.darker(0.35)).offset(y: 5)
                            RoundedRectangle(cornerRadius: 16).fill(LinearGradient(colors: [Self.tint.lighter(0.3), Self.tint], startPoint: .top, endPoint: .bottom))
                            RoundedRectangle(cornerRadius: 10).fill(Color(red: 0.07, green: 0.1, blue: 0.2)).padding(6)
                        }
                    sidePanel(engine, width: side)
                }
                .frame(width: geo.size.width, height: geo.size.height)
            }
        }
        .padding()
        .saturation(engine.isOver ? 0.25 : 1)
        .animation(.easeOut(duration: 0.6), value: engine.isOver)
        .modifier(Jolt(ticks: reduceMotion ? 0 : game.rumble))
        .sensoryFeedback(.impact(weight: .light), trigger: engine.locked)
        .sensoryFeedback(.impact(weight: .heavy), trigger: engine.lines)
        .sensoryFeedback(.impact(weight: .heavy, intensity: 1), trigger: game.rumble)
        .sensoryFeedback(.error, trigger: engine.isOver) { _, over in over }
    }

    // MARK: - Well

    private func well(_ engine: Engine, cell: CGFloat) -> some View {
        let width = cell * CGFloat(Engine.columns), height = cell * CGFloat(Engine.rows)
        return Canvas { ctx, _ in
            for r in 0..<Engine.rows {
                for c in 0..<Engine.columns {
                    let rect = CGRect(x: CGFloat(c) * cell, y: CGFloat(r) * cell, width: cell, height: cell)
                    if let kind = engine.grid[r][c] {
                        ctx.toyBlock(rect, Self.color(kind))
                    } else {
                        ctx.fill(Path(roundedRect: rect.insetBy(dx: cell * 0.45, dy: cell * 0.45), cornerRadius: 1),
                                 with: .color(.white.opacity(0.2)))
                    }
                }
            }
            if !engine.isOver {
                let color = Self.color(engine.active.kind)
                for c in engine.ghost.cells where c.row >= 0 {
                    let rect = CGRect(x: CGFloat(c.col) * cell, y: CGFloat(c.row) * cell, width: cell, height: cell)
                    let path = Path(roundedRect: rect.insetBy(dx: 1.5, dy: 1.5), cornerRadius: cell * 0.18)
                    ctx.fill(path, with: .color(color.opacity(0.18)))
                    ctx.stroke(path, with: .color(color.opacity(0.7)), lineWidth: 1.5)
                }
                for c in engine.active.cells where c.row >= 0 {
                    ctx.toyBlock(CGRect(x: CGFloat(c.col) * cell, y: CGFloat(c.row) * cell, width: cell, height: cell), color)
                }
            }
        }
        .frame(width: width, height: height)
        .overlay(alignment: .topLeading) {
            if let flash = game.flash {
                ZStack(alignment: .topLeading) {
                    ForEach(flash.rows, id: \.self) { r in
                        RowFlash(width: width, height: cell).offset(y: CGFloat(r) * cell)
                    }
                    VStack(spacing: 0) {
                        if let name = flash.name { PopupText(text: name) }
                        PopupText(text: "+\(flash.points)")
                    }
                        .frame(width: width, height: height)
                }
                .id(flash.id)
            }
        }
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { game.swipeChanged($0.translation, cell: cell) }
                .onEnded { game.swipeEnded($0.translation, velocity: $0.velocity) }
        )
        .accessibilityElement()
        .accessibilityLabel("Well")
        .accessibilityHint("Drag sideways to move, tap to turn, flick down to drop")
        .accessibilityAction(named: "Move left") { game.move(by: -1) }
        .accessibilityAction(named: "Move right") { game.move(by: 1) }
        .accessibilityAction(named: "Turn") { game.rotate() }
        .accessibilityAction(named: "Drop") { game.hardDrop() }
    }

    // MARK: - Hold and Next

    private func sidePanel(_ engine: Engine, width: CGFloat) -> some View {
        VStack(spacing: 16) {
            Button { game.hold() } label: {
                VStack(spacing: 6) {
                    Text("Hold").font(.system(.subheadline, design: .rounded, weight: .bold)).foregroundStyle(.secondary)
                    MiniPiece(kind: engine.hold, cell: 12)
                        .frame(width: width - 12, height: 40)
                        .opacity(engine.canHold ? 1 : 0.35)
                }
                .padding(.vertical, 8)
                .frame(width: width)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
                .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Self.tint.opacity(engine.canHold ? 1 : 0.25), lineWidth: 3))
            }
            .buttonStyle(.plain)
            .disabled(!engine.canHold || engine.isOver)
            .accessibilityLabel("Hold, \(engine.hold.map { "\($0)" } ?? "empty")")

            VStack(spacing: 10) {
                Text("Next").font(.system(.subheadline, design: .rounded, weight: .bold)).foregroundStyle(.secondary)
                ForEach(Array(engine.next.enumerated()), id: \.offset) { i, kind in
                    MiniPiece(kind: kind, cell: i == 0 ? 13 : 10)
                        .frame(width: width - 12, height: i == 0 ? 36 : 28)
                }
            }
            .padding(.vertical, 8)
            .frame(width: width)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Next: " + engine.next.map { "\($0)" }.joined(separator: ", "))
            Spacer(minLength: 0)
        }
    }
}

/// A piece kind drawn small and centered, for Hold and Next.
struct MiniPiece: View {
    let kind: StackFallEngine.Kind?
    let cell: CGFloat

    var body: some View {
        if let kind {
            let cells = kind.spawnCells
            let minR = cells.map(\.row).min()!, minC = cells.map(\.col).min()!
            let w = CGFloat(cells.map(\.col).max()! - minC + 1), h = CGFloat(cells.map(\.row).max()! - minR + 1)
            ZStack(alignment: .topLeading) {
                ForEach(cells, id: \.self) { c in
                    BlockCellView(color: StackFallView.color(kind), size: cell - 1)
                        .offset(x: CGFloat(c.col - minC) * cell, y: CGFloat(c.row - minR) * cell)
                }
            }
            .frame(width: w * cell, height: h * cell, alignment: .topLeading)
        } else {
            Color.clear
        }
    }
}

/// A cleared row's flash: bright, then gone.
struct RowFlash: View {
    let width: CGFloat
    let height: CGFloat
    @State private var gone = false

    var body: some View {
        RoundedRectangle(cornerRadius: 4)
            .fill(.white)
            .shadow(color: .white, radius: 8)
            .frame(width: width, height: height)
            .scaleEffect(x: 1, y: gone ? 0.1 : 1.2)
            .opacity(gone ? 0 : 0.9)
            .onAppear { withAnimation(.easeOut(duration: 0.35)) { gone = true } }
            .allowsHitTesting(false)
    }
}

/// Nudges a view down and back on every tick.
struct Jolt: ViewModifier {
    let ticks: Int
    func body(content: Content) -> some View {
        content.keyframeAnimator(initialValue: CGFloat(0), trigger: ticks) { view, y in view.offset(y: y) } keyframes: { _ in
            CubicKeyframe(7, duration: 0.03)
            CubicKeyframe(0, duration: 0.04)
        }
    }
}

/// A bright wall with big soft toy blocks on it, out of focus.
struct ToyRoomBackdrop: View {
    let tint: Color
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let dark = scheme == .dark
        ZStack {
            LinearGradient(colors: dark ? [tint.darker(0.6), tint.darker(0.8)] : [tint.lighter(0.62), tint.lighter(0.84)], startPoint: .top, endPoint: .bottom)
            Canvas { ctx, size in
                let spots: [(x: Double, y: Double, side: Double, turn: Double, color: Int)] = [
                    (0.08, 0.14, 90, -14, 0), (0.92, 0.1, 120, 18, 2), (0.96, 0.48, 80, -20, 7), (0.02, 0.56, 110, 12, 5), (0.14, 0.92, 130, 20, 3), (0.88, 0.88, 100, -10, 8),
                ]
                for s in spots {
                    var g = ctx
                    g.opacity = dark ? 0.16 : 0.3
                    g.translateBy(x: size.width * s.x, y: size.height * s.y)
                    g.rotate(by: .degrees(s.turn))
                    g.toyBlock(CGRect(x: -s.side / 2, y: -s.side / 2, width: s.side, height: s.side), BlockCellView.color(s.color))
                }
            }
            .blur(radius: 5)
        }
    }
}

#Preview {
    NavigationStack { StackFallView() }
}

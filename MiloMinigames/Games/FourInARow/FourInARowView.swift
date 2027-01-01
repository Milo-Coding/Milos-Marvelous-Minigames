import SwiftUI

struct FourInARowView: View {
    static let gameID = "fourInARow"

    var body: some View {
        TwoPlayerGameView(
            title: "Four in a Row",
            rules: "Take turns dropping a stone into a column. It falls to the lowest open space. Four in a row wins: across, down or diagonal.\n\nTap a column, or hold and slide to aim before you let go.",
            look: .wood,
            session: TwoPlayerSession<FourInARowEngine>(gameID: Self.gameID) { engine, level, seed in
                FourInARowAI.move(in: engine, level: level, seed: seed)
            },
            makeEngine: { FourInARowEngine() },
            progress: { "\(plural($0.discCount, "stone")) played" },
            flipsBoard: false,
            marker: { _, player in StonePiece(player: player) },
            board: { session, engine in FourInARowBoardView(session: session, engine: engine) }
        )
    }
}

struct FourInARowBoardView: View {
    let session: TwoPlayerSession<FourInARowEngine>
    let engine: FourInARowEngine

    private typealias E = FourInARowEngine

    /// The column under the finger.
    @State private var aim: Int?

    var body: some View {
        GeometryReader { geo in
            let s = min(geo.size.width / (CGFloat(E.columns) + 0.3), geo.size.height / (CGFloat(E.rows) + 1.3))
            VStack(spacing: 0) {
                // Room above the board for the stone about to drop.
                ZStack(alignment: .topLeading) {
                    Color.clear
                    if let aim, canDrop(aim) {
                        StonePiece(player: session.player(ofSeat: engine.currentPlayer))
                            .frame(width: s * 0.84).offset(x: (CGFloat(aim) + 0.08) * s, y: s * 0.02)
                    }
                }
                .frame(width: s * CGFloat(E.columns), height: s * 0.9)
                board(s)
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { aim = column(at: $0.location.x, s: s) }
                .onEnded { _ in
                    if let aim, canDrop(aim) { session.play(aim) }
                    aim = nil
                })
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .aspectRatio((CGFloat(E.columns) + 0.3) / (CGFloat(E.rows) + 1.3), contentMode: .fit)
        .sensoryFeedback(.selection, trigger: aim) { _, new in new != nil }
        .sensoryFeedback(.impact(weight: .medium), trigger: engine.lastCell)
        .sensoryFeedback(.success, trigger: engine.winningCells != nil)
    }

    private func canDrop(_ col: Int) -> Bool { session.canHumanMove && engine.landingRow(col) != nil }

    private func column(at x: CGFloat, s: CGFloat) -> Int { min(E.columns - 1, max(0, Int(x / s))) }

    private func board(_ s: CGFloat) -> some View {
        ZStack(alignment: .topLeading) {
            // Stones fall behind the front of the board.
            RoundedRectangle(cornerRadius: s * 0.3).fill(Color(red: 0.16, green: 0.09, blue: 0.05))
            ForEach(0..<(E.columns * E.rows), id: \.self) { stone($0, s: s) }
            BoardFront(s: s, glow: engine.winningCells ?? engine.lastCell.map { [$0] } ?? [], isWon: engine.winningCells != nil)
        }
        .frame(width: s * CGFloat(E.columns), height: s * CGFloat(E.rows))
        .clipShape(RoundedRectangle(cornerRadius: s * 0.3))
        .shadow(color: .black.opacity(0.35), radius: 10, y: 8)
        .overlay {
            HStack(spacing: 0) {
                ForEach(0..<E.columns, id: \.self) { col in
                    Color.clear
                        .accessibilityElement()
                        .accessibilityLabel("Column \(col + 1), \(E.rows - (engine.landingRow(col).map { $0 + 1 } ?? 0)) of \(E.rows) filled")
                        .accessibilityAddTraits(canDrop(col) ? .isButton : [])
                        .accessibilityAction { _ = session.play(col) }
                }
            }
            .allowsHitTesting(false)
        }
    }

    @ViewBuilder private func stone(_ cell: Int, s: CGFloat) -> some View {
        if let seat = engine.cells[cell] {
            let row = cell / E.columns
            StonePiece(player: session.player(ofSeat: seat))
                .frame(width: s * 0.9, height: s * 0.9)
                .modifier(Falling(height: s * CGFloat(row + 1), duration: 0.16 + 0.05 * Double(row), isNew: cell == engine.lastCell))
                .position(x: (CGFloat(cell % E.columns) + 0.5) * s, y: (CGFloat(row) + 0.5) * s)
        }
    }
}

/// Drops a stone in from above, with a small bounce.
private struct Falling: ViewModifier {
    let height: CGFloat
    let duration: Double
    let isNew: Bool
    @State private var hasLanded = false

    func body(content: Content) -> some View {
        content.keyframeAnimator(initialValue: isNew && !hasLanded ? -height : 0, trigger: hasLanded) { view, y in view.offset(y: y) } keyframes: { _ in
            if isNew {
                MoveKeyframe(-height)
                CubicKeyframe(0, duration: duration)
                CubicKeyframe(-height * 0.09, duration: 0.09)
                CubicKeyframe(0, duration: 0.09)
            } else {
                MoveKeyframe(0)
            }
        }
        .onAppear { hasLanded = true }
    }
}

/// The wooden front, with a hole for every space.
private struct BoardFront: View {
    let s: CGFloat
    /// The winning stones, or the last one dropped.
    let glow: [Int]
    let isWon: Bool

    var body: some View {
        Canvas { ctx, size in
            var front = Path(CGRect(origin: .zero, size: size)), holes = Path()
            for cell in 0..<(FourInARowEngine.columns * FourInARowEngine.rows) { holes.addEllipse(in: hole(cell)) }
            front.addPath(holes)
            var wood = ctx
            wood.clip(to: front, style: FillStyle(eoFill: true))
            wood.wood(Path(CGRect(origin: .zero, size: size)), Color(red: 0.69, green: 0.44, blue: 0.24), seed: 5)
            ctx.stroke(holes, with: .color(Color(red: 0.25, green: 0.13, blue: 0.06).opacity(0.8)), lineWidth: s * 0.05)
            ctx.stroke(holes.offsetBy(dx: 0, dy: s * 0.03), with: .color(.white.opacity(0.18)), lineWidth: s * 0.025)
            for cell in glow { ctx.stroke(Path(ellipseIn: hole(cell).insetBy(dx: -s * 0.02, dy: -s * 0.02)), with: .color(.white.opacity(isWon ? 1 : 0.6)), lineWidth: s * (isWon ? 0.09 : 0.04)) }
        }
        .allowsHitTesting(false)
    }

    private func hole(_ cell: Int) -> CGRect {
        CGRect(x: CGFloat(cell % FourInARowEngine.columns) * s, y: CGFloat(cell / FourInARowEngine.columns) * s, width: s, height: s).insetBy(dx: s * 0.1, dy: s * 0.1)
    }
}

#Preview {
    NavigationStack { FourInARowView() }
}

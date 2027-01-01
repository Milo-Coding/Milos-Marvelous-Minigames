import SwiftUI

struct GridBlastView: View {
    @State private var game = GridBlastGame()

    /// The coordinate space drags and the board's frame are measured in.
    static let play = "gridBlastPlay"
    static let tint = Color(red: 0.36, green: 0.34, blue: 0.9)

    static let rules = """
        Drag a piece from the tray onto the grid. Fill a whole row or column and it clears.

        • Pieces never turn.
        • Clear with one placement after another to build a Streak. It multiplies every clear.
        • Clearing several lines at once pays far more than one by one.
        • Once all three pieces are placed, you get three more.
        • The game ends when none of them fit.

        The pieces are picked at random, and the mix never changes during a game.
        """

    var body: some View {
        RunScreen(session: game.session, title: "Grid Blast", tint: Self.tint, rules: Self.rules,
                  summary: { "Score \($0.score.formatted())" },
                  result: { ("No Room Left", plural($0.linesCleared, "line")) },
                  isSettled: game.burst == nil, backdrop: AnyView(ToyRoomBackdrop(tint: Self.tint)),
                  onPlay: { game.session.play(GridBlastEngine()) },
                  board: playing)
    }

    private func playing(_ engine: GridBlastEngine) -> some View {
        VStack(spacing: 20) {
            RunHeader(score: engine.score, best: game.session.shownBest)
            streak(engine)
            Spacer(minLength: 0)
            board(engine)
                .padding(8)
                .background {
                    RoundedRectangle(cornerRadius: 20).fill(Self.tint.darker(0.4)).offset(y: 6)
                    RoundedRectangle(cornerRadius: 20).fill(LinearGradient(colors: [Self.tint.lighter(0.25), Self.tint], startPoint: .top, endPoint: .bottom))
                }
            tray(engine)
            Spacer(minLength: 0)
        }
        .padding()
        .coordinateSpace(.named(Self.play))
        .overlay { draggedPiece(engine) }
        .saturation(engine.isOver && game.burst == nil ? 0.25 : 1)
        .animation(.easeOut(duration: 0.6), value: engine.isOver && game.burst == nil)
        .sensoryFeedback(.impact(weight: .light), trigger: engine.placements)
        .sensoryFeedback(.impact(weight: .heavy, intensity: 1), trigger: engine.linesCleared)
        .sensoryFeedback(.selection, trigger: game.drag?.index)
        .sensoryFeedback(.error, trigger: engine.isOver) { _, over in over }
    }

    /// The Streak, always in its place so nothing jumps when it starts.
    private func streak(_ engine: GridBlastEngine) -> some View {
        let isOn = engine.streak >= 1
        return Label(isOn ? "Streak ×\(engine.streak)" : "No Streak", systemImage: "flame.fill")
            .font(.system(.headline, design: .rounded, weight: .heavy))
            .foregroundStyle(isOn ? AnyShapeStyle(.white) : AnyShapeStyle(.secondary))
            .padding(.horizontal, 16).padding(.vertical, 7)
            .background(isOn ? AnyShapeStyle(Color.orange.gradient) : AnyShapeStyle(.primary.opacity(0.07)), in: Capsule())
            .scaleEffect(1 + 0.04 * Double(min(engine.streak, 6)))
            .animation(.spring(duration: 0.3, bounce: 0.4), value: engine.streak)
    }

    // MARK: - Board

    private func board(_ engine: GridBlastEngine) -> some View {
        let n = GridBlastEngine.size
        let dragged = game.drag.flatMap { engine.tray[$0.index] }
        let target = game.target
        let ghost: Set<GridBlastEngine.Cell> = {
            guard let dragged, let target else { return [] }
            return Set(dragged.cells.map { .init(row: target.row + $0.row, col: target.col + $0.col) })
        }()
        let clearing: (rows: [Int], cols: [Int]) = {
            guard let dragged, let target else { return ([], []) }
            return engine.wouldClear(dragged, at: target)
        }()
        return GeometryReader { geo in
            let cell = geo.size.width / CGFloat(n)
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 12).fill(Color(red: 0.09, green: 0.08, blue: 0.24))
                ForEach(0..<n, id: \.self) { r in
                    ForEach(0..<n, id: \.self) { c in
                        let pos = GridBlastEngine.Cell(row: r, col: c)
                        let lit = clearing.rows.contains(r) || clearing.cols.contains(c)
                        Group {
                            if let color = engine.grid[r][c] {
                                BlockCellView(color: BlockCellView.color(color), size: cell - 2)
                                    .overlay { if lit { RoundedRectangle(cornerRadius: cell * 0.18).fill(.white.opacity(0.45)) } }
                            } else if let dragged, ghost.contains(pos) {
                                BlockCellView(color: BlockCellView.color(dragged.color), size: cell - 2, opacity: lit ? 0.85 : 0.4)
                            } else {
                                RoundedRectangle(cornerRadius: cell * 0.15)
                                    .fill(.white.opacity(0.07))
                                    .frame(width: cell - 2, height: cell - 2)
                            }
                        }
                        .offset(x: CGFloat(c) * cell + 1, y: CGFloat(r) * cell + 1)
                    }
                }
                if let burst = game.burst {
                    ForEach(Array(burst.cells.keys), id: \.self) { pos in
                        BlockBurstView(color: BlockCellView.color(burst.cells[pos] ?? 0), size: cell - 2)
                            .offset(x: CGFloat(pos.col) * cell + 1, y: CGFloat(pos.row) * cell + 1)
                    }
                    .id(burst.id)
                    pointsPopup(burst)
                        .frame(width: geo.size.width, height: geo.size.height)
                        .id("points\(burst.id)")
                }
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(Self.play)) } action: { game.boardFrame = $0 }
        .accessibilityElement()
        .accessibilityLabel("Grid, \(engine.grid.joined().count { $0 != nil }) of 64 cells filled")
    }

    private func pointsPopup(_ burst: GridBlastGame.Burst) -> some View {
        VStack(spacing: 0) {
            if burst.lines >= 2 { PopupText(text: "\(burst.lines) Lines!") }
            PopupText(text: burst.streak >= 2 ? "+\(burst.points)  ×\(burst.streak)" : "+\(burst.points)")
        }
    }

    // MARK: - Tray

    private func tray(_ engine: GridBlastEngine) -> some View {
        let slot = max(game.boardFrame.width / 3, 1)
        let mini = slot / 5.6
        return HStack(spacing: 0) {
            ForEach(0..<GridBlastEngine.traySize, id: \.self) { i in
                ZStack {
                    if let piece = engine.tray[i], game.drag?.index != i {
                        PieceView(piece: piece, cell: mini, dimmed: !engine.fitsAnywhere(piece))
                            .transition(.scale.combined(with: .opacity))
                    }
                }
                .frame(width: slot, height: slot * 0.9)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0, coordinateSpace: .named(Self.play))
                        .onChanged { game.dragChanged(i, location: $0.location) }
                        .onEnded { _ in withAnimation(.spring(duration: 0.25)) { game.dragEnded() } }
                )
                .accessibilityLabel(engine.tray[i].map { "Piece of \($0.cells.count) blocks" } ?? "Placed")
            }
        }
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 24))
        .animation(.spring(duration: 0.3), value: engine.tray)
    }

    /// The piece under the finger, full size, floating above it.
    @ViewBuilder
    private func draggedPiece(_ engine: GridBlastEngine) -> some View {
        if let d = game.drag, let piece = engine.tray[d.index] {
            let o = game.pieceOrigin(piece, finger: d.location)
            PieceView(piece: piece, cell: game.cellSize, dimmed: false)
                .shadow(color: .black.opacity(0.25), radius: 8, y: 6)
                .position(x: o.x + CGFloat(piece.width) * game.cellSize / 2,
                          y: o.y + CGFloat(piece.height) * game.cellSize / 2)
                .allowsHitTesting(false)
        }
    }
}

/// A piece drawn at a given cell size.
struct PieceView: View {
    let piece: GridBlastEngine.Piece
    let cell: CGFloat
    let dimmed: Bool

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(piece.cells, id: \.self) { c in
                BlockCellView(color: BlockCellView.color(piece.color), size: max(cell - 2, 1))
                    .offset(x: CGFloat(c.col) * cell + 1, y: CGFloat(c.row) * cell + 1)
            }
        }
        .frame(width: CGFloat(piece.width) * cell, height: CGFloat(piece.height) * cell, alignment: .topLeading)
        .saturation(dimmed ? 0 : 1)
        .opacity(dimmed ? 0.45 : 1)
    }
}

/// Points that float up and fade once.
struct PopupText: View {
    let text: String
    @State private var up = false

    var body: some View {
        Text(text)
            .font(.system(size: 34, weight: .heavy, design: .rounded))
            .foregroundStyle(.white)
            .shadow(color: .black.opacity(0.5), radius: 4)
            .offset(y: up ? -40 : 0)
            .opacity(up ? 0 : 1)
            .onAppear { withAnimation(.easeOut(duration: 0.9)) { up = true } }
            .allowsHitTesting(false)
    }
}

#Preview {
    NavigationStack { GridBlastView() }
}

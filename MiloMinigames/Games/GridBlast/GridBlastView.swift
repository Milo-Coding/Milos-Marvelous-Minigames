import SwiftUI

struct GridBlastView: View {
    @State private var game = GridBlastGame()
    @State private var isPaused = false
    @State private var confirmAbandon = false
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dismiss) private var dismiss

    /// The coordinate space drags and the board's frame are measured in.
    static let play = "gridBlastPlay"
    static let tint = Color.indigo

    static let rules = "Drag a piece from the tray onto the grid. Fill a whole row or column to clear it. Clear with placement after placement to build a Streak that multiplies your points. Once all three pieces are placed you get three more; the game ends when none of them fit."

    var body: some View {
        Group {
            if let engine = game.engine {
                playing(engine)
            } else {
                PuzzleSetupView(
                    gameID: GridBlastGame.gameID,
                    rules: Self.rules + "\n\n" + bestScoresLine(GridBlastGame.gameID),
                    savedSummary: game.pendingSave.map { "\($0.difficulty.title) · Score \($0.score)" },
                    startNeedsConfirmation: game.newGameNeedsConfirmation,
                    onResume: game.resumeSave,
                    onStart: { game.abandon(); game.newGame($0) }
                )
            }
        }
        .navigationTitle("Grid Blast")
        .navigationBarTitleDisplayMode(.inline)
        .pauseMenu(isPaused: $isPaused, canPause: game.engine.map { !$0.isOver } ?? false, tint: Self.tint,
                   summary: game.engine.map { "\($0.difficulty.title) · Score \($0.score)" } ?? "", rules: Self.rules, onRestart: { if let d = game.engine?.difficulty { game.newGame(d) } }, restartLosesRun: true)
        .toolbar {
            if game.engine != nil {
                Button("New Game") {
                    if game.newGameNeedsConfirmation { confirmAbandon = true } else { game.abandon() }
                }
            }
        }
        .confirmationDialog("Abandon current game?", isPresented: $confirmAbandon, titleVisibility: .visible) {
            Button("Abandon Game", role: .destructive) { game.abandon() }
        }
        .onAppear { game.loadSave() }
        .onDisappear { game.persist() }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { game.persist() }
        }
    }

    private func playing(_ engine: GridBlastEngine) -> some View {
        VStack(spacing: 18) {
            header(engine)
            Spacer(minLength: 0)
            board(engine)
            tray(engine)
            Spacer(minLength: 0)
        }
        .padding()
        .coordinateSpace(.named(Self.play))
        .overlay { draggedPiece(engine) }
        .sensoryFeedback(.impact(weight: .light), trigger: engine.placements)
        .sensoryFeedback(.impact(weight: .heavy, intensity: 1), trigger: engine.linesCleared)
        .sensoryFeedback(.selection, trigger: game.drag?.index)
        .sensoryFeedback(.error, trigger: engine.isOver) { _, over in over }
        .overlay {
            if engine.isOver && game.burst == nil {
                ScoreCardView(title: "No Room Left", score: engine.score, best: game.shownBest,
                              isNewBest: game.isNewBest,
                              detail: "\(engine.difficulty.title) · \(plural(engine.linesCleared, "line"))",
                              tint: Self.tint,
                              onPlayAgain: { game.newGame(engine.difficulty) },
                              onBack: { dismiss() })
                    .transition(.scale.combined(with: .opacity))
            }
        }
        .animation(.spring(duration: 0.35), value: engine.isOver && game.burst == nil)
    }

    private func header(_ engine: GridBlastEngine) -> some View {
        HStack(alignment: .bottom) {
            VStack(alignment: .leading) {
                Text("Score").font(.caption).foregroundStyle(.secondary)
                Text("\(engine.score)")
                    .font(.largeTitle.bold().monospacedDigit())
                    .contentTransition(.numericText())
                    .animation(.snappy, value: engine.score)
            }
            Spacer()
            if engine.streak >= 2 {
                Text("Streak ×\(engine.streak)")
                    .font(.headline)
                    .foregroundStyle(.orange)
                    .padding(.horizontal, 10).padding(.vertical, 4)
                    .background(.orange.opacity(0.15), in: Capsule())
                    .transition(.scale.combined(with: .opacity))
            }
            Spacer()
            VStack(alignment: .trailing) {
                Text("Best · \(engine.difficulty.title)").font(.caption).foregroundStyle(.secondary)
                Text("\(game.shownBest)").font(.title2.bold().monospacedDigit())
            }
        }
        .animation(.spring(duration: 0.3), value: engine.streak)
        .accessibilityElement(children: .combine)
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
                RoundedRectangle(cornerRadius: 10).fill(Color.secondary.opacity(0.12))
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
                                    .fill(Color.secondary.opacity(0.10))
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
        PopupText(text: burst.streak >= 2 ? "+\(burst.points)  ×\(burst.streak)" : "+\(burst.points)")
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

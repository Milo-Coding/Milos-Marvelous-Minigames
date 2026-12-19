import SwiftUI

struct StackFallView: View {
    typealias Engine = StackFallEngine

    @State private var game = StackFallGame()
    @State private var confirmAbandon = false
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dismiss) private var dismiss

    static let tint = Color.teal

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

    var body: some View {
        Group {
            if let engine = game.engine {
                playing(engine)
            } else {
                PuzzleSetupView(
                    gameID: StackFallGame.gameID,
                    rules: "Pieces fall into the well. Drag sideways to move, tap to turn, drag down to drop faster, or flick down to drop at once. Hold keeps one piece for later. Fill a row to clear it; every 10 rows the pieces fall faster. The game ends when a new piece has no room.\n\n" + bestScoresLine(StackFallGame.gameID),
                    savedSummary: game.pendingSave.map { "\($0.difficulty.title) · Score \($0.score) · Level \($0.level)" },
                    startNeedsConfirmation: game.newGameNeedsConfirmation,
                    onResume: game.resumeSave,
                    onStart: { game.abandon(); game.newGame($0) }
                )
            }
        }
        .navigationTitle("Stack Fall")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let engine = game.engine {
                if !engine.isOver && !game.isPaused {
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

    private func playing(_ engine: Engine) -> some View {
        VStack(spacing: 12) {
            header(engine)
            GeometryReader { geo in
                let side: CGFloat = 76
                let cell = floor(min((geo.size.width - side - 12) / CGFloat(Engine.columns),
                                     geo.size.height / CGFloat(Engine.rows)))
                HStack(alignment: .top, spacing: 12) {
                    well(engine, cell: cell)
                    sidePanel(engine, width: side)
                }
                .frame(width: geo.size.width, height: geo.size.height)
            }
        }
        .padding()
        .sensoryFeedback(.impact(weight: .light), trigger: engine.locked)
        .sensoryFeedback(.impact(weight: .heavy), trigger: engine.lines)
        .sensoryFeedback(.impact(weight: .heavy, intensity: 1), trigger: game.rumble)
        .sensoryFeedback(.error, trigger: engine.isOver) { _, over in over }
        .overlay {
            if game.isPaused && !engine.isOver {
                pauseCard(engine)
            } else if engine.isOver {
                ScoreCardView(title: "Game Over", score: engine.score, best: game.shownBest,
                              isNewBest: game.isNewBest,
                              detail: "Level \(engine.level) · \(plural(engine.lines, "row"))",
                              tint: Self.tint,
                              onPlayAgain: { game.newGame(engine.difficulty) },
                              onBack: { dismiss() })
                    .transition(.scale.combined(with: .opacity))
            }
        }
        .animation(.spring(duration: 0.35), value: engine.isOver)
    }

    private func header(_ engine: Engine) -> some View {
        HStack(alignment: .bottom) {
            stat("Score", "\(engine.score)", big: true)
            Spacer()
            stat("Level", "\(engine.level)")
            Spacer()
            stat("Rows", "\(engine.lines)")
            Spacer()
            stat("Best · \(engine.difficulty.title)", "\(game.shownBest)")
        }
        .accessibilityElement(children: .combine)
    }

    private func stat(_ label: String, _ value: String, big: Bool = false) -> some View {
        VStack(alignment: big ? .leading : .center) {
            Text(label).font(.caption).foregroundStyle(.secondary)
            Text(value)
                .font((big ? Font.title : .title3).bold().monospacedDigit())
                .contentTransition(.numericText())
        }
    }

    // MARK: - Well

    private func well(_ engine: Engine, cell: CGFloat) -> some View {
        let width = cell * CGFloat(Engine.columns), height = cell * CGFloat(Engine.rows)
        return Canvas { ctx, _ in
            for r in 0..<Engine.rows {
                for c in 0..<Engine.columns {
                    let rect = CGRect(x: CGFloat(c) * cell, y: CGFloat(r) * cell, width: cell, height: cell)
                    if let kind = engine.grid[r][c] {
                        Self.drawBlock(ctx, rect, Self.color(kind))
                    } else {
                        ctx.fill(Path(roundedRect: rect.insetBy(dx: cell * 0.45, dy: cell * 0.45), cornerRadius: 1),
                                 with: .color(.secondary.opacity(0.25)))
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
                    Self.drawBlock(ctx, CGRect(x: CGFloat(c.col) * cell, y: CGFloat(c.row) * cell, width: cell, height: cell), color)
                }
            }
        }
        .frame(width: width, height: height)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.secondary.opacity(0.12)).padding(-4))
        .overlay(alignment: .topLeading) {
            if let flash = game.flash {
                ZStack(alignment: .topLeading) {
                    ForEach(flash.rows, id: \.self) { r in
                        RowFlash(width: width, height: cell).offset(y: CGFloat(r) * cell)
                    }
                    PopupText(text: "+\(flash.points)")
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

    /// One bevelled block, drawn like `BlockCellView`.
    static func drawBlock(_ ctx: GraphicsContext, _ rect: CGRect, _ color: Color) {
        let r = rect.insetBy(dx: 1, dy: 1)
        let radius = r.width * 0.18
        let outer = Path(roundedRect: r, cornerRadius: radius)
        ctx.fill(outer, with: .color(color))
        ctx.fill(outer, with: .linearGradient(
            Gradient(colors: [.white.opacity(0.45), .clear, .black.opacity(0.22)]),
            startPoint: r.origin, endPoint: CGPoint(x: r.maxX, y: r.maxY)))
        ctx.fill(Path(roundedRect: r.insetBy(dx: r.width * 0.16, dy: r.width * 0.16), cornerRadius: radius * 0.6),
                 with: .color(color))
        ctx.stroke(outer, with: .color(.black.opacity(0.15)), lineWidth: max(0.5, r.width * 0.03))
    }

    // MARK: - Hold and Next

    private func sidePanel(_ engine: Engine, width: CGFloat) -> some View {
        VStack(spacing: 16) {
            Button { game.hold() } label: {
                VStack(spacing: 6) {
                    Text("Hold").font(.caption.bold()).foregroundStyle(.secondary)
                    MiniPiece(kind: engine.hold, cell: 12)
                        .frame(width: width - 12, height: 40)
                        .opacity(engine.canHold ? 1 : 0.35)
                }
                .padding(.vertical, 8)
                .frame(width: width)
                .background(RoundedRectangle(cornerRadius: 10).fill(Color.secondary.opacity(0.12)))
                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Self.tint.opacity(engine.canHold ? 0.8 : 0.2), lineWidth: 2))
            }
            .buttonStyle(.plain)
            .disabled(!engine.canHold || engine.isOver)
            .accessibilityLabel("Hold, \(engine.hold.map { "\($0)" } ?? "empty")")

            VStack(spacing: 10) {
                Text("Next").font(.caption.bold()).foregroundStyle(.secondary)
                ForEach(Array(engine.next.enumerated()), id: \.offset) { i, kind in
                    MiniPiece(kind: kind, cell: i == 0 ? 13 : 10)
                        .frame(width: width - 12, height: i == 0 ? 36 : 28)
                }
            }
            .padding(.vertical, 8)
            .frame(width: width)
            .background(RoundedRectangle(cornerRadius: 10).fill(Color.secondary.opacity(0.12)))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Next: " + engine.next.map { "\($0)" }.joined(separator: ", "))
            Spacer(minLength: 0)
        }
    }

    // MARK: - Pause

    /// Covers the Well so a paused game can't be studied.
    private func pauseCard(_ engine: Engine) -> some View {
        ZStack {
            Rectangle().fill(.background).ignoresSafeArea()
            VStack(spacing: 14) {
                Image(systemName: "pause.circle.fill").font(.system(size: 56)).foregroundStyle(Self.tint)
                Text("Paused").font(.largeTitle.bold())
                Text("\(engine.difficulty.title) · Score \(engine.score) · Level \(engine.level)")
                    .foregroundStyle(.secondary)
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

#Preview {
    NavigationStack { StackFallView() }
}

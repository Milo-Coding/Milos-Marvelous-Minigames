import SwiftUI

struct DotsAndBoxesView: View {
    @State private var game = DotsAndBoxesGame()
    @State private var useCustomSize = false
    @AppStorage("dotsAndBoxes.customRows") private var customRows = 6
    @AppStorage("dotsAndBoxes.customCols") private var customCols = 5
    @State private var vsComputer = true
    @State private var level: DotsAndBoxesAILevel = .medium
    @AppStorage("dotsAndBoxes.firstMove") private var firstMove: FirstMove = .first
    @AppStorage("dotsAndBoxes.flipBoard") private var flipEachTurn = false
    @State private var isPaused = false
    @State private var confirmAbandon = false
    @Environment(\.scenePhase) private var scenePhase

    /// The color of whoever sits in `seat`: blue for Player 1 / You.
    static func color(ofSeat seat: Int, in game: DotsAndBoxesGame) -> Color {
        PlayerColors.of(player: game.player(ofSeat: seat))
    }

    static let rules = "Take turns drawing a line between two dots. Close a box to claim it and go again. Most boxes wins."

    var body: some View {
        Group {
            if let engine = game.engine {
                playing(engine)
            } else {
                setup
            }
        }
        .navigationTitle("Dots and Boxes")
        .navigationBarTitleDisplayMode(.inline)
        .pauseMenu(isPaused: $isPaused, canPause: game.engine.map { !$0.isFinished } ?? false, tint: .blue,
                   summary: game.engine.map { "\($0.score(of: game.player1Seat)) – \($0.score(of: 1 - game.player1Seat))" } ?? "",
                   rules: Self.rules, onRestart: restart, restartLosesRun: true)
        .toolbar {
            if game.engine != nil {
                Button("New Game") {
                    if game.newGameNeedsConfirmation { confirmAbandon = true } else { game.abandon() }
                }
            }
        }
        .confirmationDialog("Abandon current game?", isPresented: Binding(
            get: { confirmAbandon && game.engine != nil }, set: { confirmAbandon = $0 }
        ), titleVisibility: .visible) {
            Button("Abandon Game", role: .destructive) { game.abandon() }
        } message: {
            Text("The boxes drawn so far will be lost.")
        }
        .sensoryFeedback(.selection, trigger: game.engine?.lastMove)
        .onAppear { game.loadSave() }
        .onDisappear { game.persist() }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { game.persist() }
        }
    }

    // MARK: - Setup

    private var opponent: DotsAndBoxesOpponent { vsComputer ? .computer(level) : .friend }

    /// Keeps a stored size inside `range` even if the stepper overshoots.
    private func clamped(_ value: Binding<Int>, to range: ClosedRange<Int>) -> Binding<Int> {
        Binding(
            get: { min(max(value.wrappedValue, range.lowerBound), range.upperBound) },
            set: { value.wrappedValue = min(max($0, range.lowerBound), range.upperBound) }
        )
    }

    /// Custom sizes are clamped in case stored values predate a limit change.
    private var chosenSize: (rows: Int, cols: Int) {
        guard useCustomSize else { return (DotsAndBoxesGame.standardSize, DotsAndBoxesGame.standardSize) }
        return (min(max(customRows, DotsAndBoxesGame.minSize), DotsAndBoxesEngine.maxRows),
                min(max(customCols, DotsAndBoxesGame.minSize), DotsAndBoxesEngine.maxCols))
    }

    /// A new game with the same settings.
    private func restart() {
        guard let engine = game.engine else { return }
        game.newGame(rows: engine.rows, cols: engine.cols, opponent: game.opponent, firstMove: game.firstMove)
    }

    private var setup: some View {
        Form {
            if let save = game.pendingSave {
                Section {
                    Button {
                        game.resumeSave()
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Label("Resume", systemImage: "play.fill").font(.headline)
                            Text(summary(of: save)).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            Section("Opponent") {
                Picker("Opponent", selection: $vsComputer) {
                    Text("Computer").tag(true)
                    Text("2 Players").tag(false)
                }
                .pickerStyle(.segmented)
                if vsComputer {
                    Picker("Difficulty", selection: $level) {
                        ForEach(DotsAndBoxesAILevel.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                } else {
                    FlipBoardToggle(isOn: $flipEachTurn)
                }
            }
            FirstMoveSection(firstMove: $firstMove, vsComputer: vsComputer)
            Section("Board") {
                Picker("Size", selection: $useCustomSize) {
                    Text("\(DotsAndBoxesGame.standardSize) × \(DotsAndBoxesGame.standardSize)").tag(false)
                    Text("Custom").tag(true)
                }
                .pickerStyle(.segmented)
                if useCustomSize {
                    Stepper("Rows: \(chosenSize.rows)",
                            value: clamped($customRows, to: DotsAndBoxesGame.minSize...DotsAndBoxesEngine.maxRows),
                            in: DotsAndBoxesGame.minSize...DotsAndBoxesEngine.maxRows)
                    Stepper("Columns: \(chosenSize.cols)",
                            value: clamped($customCols, to: DotsAndBoxesGame.minSize...DotsAndBoxesEngine.maxCols),
                            in: DotsAndBoxesGame.minSize...DotsAndBoxesEngine.maxCols)
                    BoardSizePreview(rows: chosenSize.rows, cols: chosenSize.cols)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .accessibilityHidden(true)
                }
            }
            Section {
                Button {
                    if game.newGameNeedsConfirmation {
                        confirmAbandon = true
                    } else {
                        game.newGame(rows: chosenSize.rows, cols: chosenSize.cols, opponent: opponent, firstMove: firstMove)
                    }
                } label: {
                    Text(game.pendingSave == nil ? "Start" : "Start New Game")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                }
            } footer: {
                Text(Self.rules)
            }
        }
        .confirmationDialog("Abandon saved game?", isPresented: Binding(
            get: { confirmAbandon && game.engine == nil }, set: { confirmAbandon = $0 }
        ), titleVisibility: .visible) {
            Button("Start New Game", role: .destructive) {
                game.abandon()
                game.newGame(rows: chosenSize.rows, cols: chosenSize.cols, opponent: opponent, firstMove: firstMove)
            }
        }
    }

    private func summary(of save: DotsAndBoxesGame.Save) -> String {
        let e = save.engine
        let who: String
        switch save.opponent {
        case let .computer(level): who = "vs Computer (\(level.title))"
        case .friend: who = "2 Players"
        }
        let p1 = save.player1Seat ?? 0
        return "\(who) · \(e.rows)×\(e.cols) · \(e.score(of: p1))–\(e.score(of: 1 - p1))"
    }

    // MARK: - Playing

    private func playing(_ engine: DotsAndBoxesEngine) -> some View {
        VStack(spacing: 16) {
            HStack(spacing: 12) {
                scoreCard(player: game.player1Seat, engine: engine)
                scoreCard(player: 1 - game.player1Seat, engine: engine)
            }
            Text(status(engine))
                .font(.headline)
                .foregroundStyle(engine.isFinished ? .primary : Self.color(ofSeat: engine.currentPlayer, in: game))
                .contentTransition(.opacity)
                .animation(.default, value: engine.currentPlayer)

            DotsAndBoxesBoardView(game: game, engine: engine)

            Spacer(minLength: 0)
        }
        .padding()
        .flippedForTurn(isFlipped(engine))
        .overlay {
            if engine.isFinished { endCard(engine) }
        }
    }

    /// Player 2 is up in a 2 Players game with flipping on.
    private func isFlipped(_ engine: DotsAndBoxesEngine) -> Bool {
        guard flipEachTurn, !engine.isFinished, case .friend = game.opponent else { return false }
        return game.player(ofSeat: engine.currentPlayer) == 1
    }

    private func scoreCard(player: Int, engine: DotsAndBoxesEngine) -> some View {
        let active = !engine.isFinished && engine.currentPlayer == player
        return VStack(spacing: 2) {
            Text(game.playerName(player)).font(.subheadline)
            Text("\(engine.score(of: player))")
                .font(.title.bold().monospacedDigit())
                .contentTransition(.numericText())
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .background(Self.color(ofSeat: player, in: game).opacity(active ? 0.25 : 0.08), in: RoundedRectangle(cornerRadius: 12))
        .overlay {
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(Self.color(ofSeat: player, in: game), lineWidth: active ? 2 : 0)
        }
        .animation(.default, value: active)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    private func status(_ engine: DotsAndBoxesEngine) -> String {
        if engine.isFinished { return "Game over" }
        if game.isComputerTurn { return "Computer is thinking…" }
        if case .computer = game.opponent { return "Your turn" }
        return "\(game.playerName(engine.currentPlayer))'s turn"
    }

    private func endCard(_ engine: DotsAndBoxesEngine) -> some View {
        let title: String
        switch (engine.winner.map(game.player(ofSeat:)), game.opponent) {
        case (nil, _): title = "It's a Tie"
        case (0, .computer): title = "You Win!"
        case (1, .computer): title = "Computer Wins"
        case (_?, _): title = "\(game.playerName(engine.winner!)) Wins!"
        }
        return VStack(spacing: 12) {
            Text(title).font(.largeTitle.bold())
            Text("\(engine.score(of: game.player1Seat)) – \(engine.score(of: 1 - game.player1Seat))").font(.title2.monospacedDigit()).foregroundStyle(.secondary)
            Button("Play Again", action: restart)
                .buttonStyle(.borderedProminent)
            Button("Change Settings") { game.abandon() }
        }
        .padding(32)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 24))
        .shadow(radius: 20)
    }
}

struct DotsAndBoxesBoardView: View {
    let game: DotsAndBoxesGame
    let engine: DotsAndBoxesEngine

    static let marginRatio: CGFloat = 0.3

    var body: some View {
        GeometryReader { geo in
            // Margin is a fraction of a box so dots on the edge stay tappable.
            let s = min(geo.size.width / (CGFloat(engine.cols) + 2 * Self.marginRatio),
                        geo.size.height / (CGFloat(engine.rows) + 2 * Self.marginRatio))
            let margin = s * Self.marginRatio
            let point = { (r: Int, c: Int) in CGPoint(x: margin + CGFloat(c) * s, y: margin + CGFloat(r) * s) }

            ZStack(alignment: .topLeading) {
                ForEach(0..<(engine.rows * engine.cols), id: \.self) { box in
                    if let owner = engine.owners[box] {
                        let r = box / engine.cols, c = box % engine.cols
                        let color = DotsAndBoxesView.color(ofSeat: owner, in: game)
                        Rectangle()
                            .fill(color.opacity(0.3))
                            .overlay {
                                Text(game.playerInitial(owner))
                                    .font(.system(size: s * 0.4, weight: .bold, design: .rounded))
                                    .foregroundStyle(color)
                            }
                            .frame(width: s, height: s)
                            .position(x: point(r, c).x + s / 2, y: point(r, c).y + s / 2)
                            .transition(.scale.combined(with: .opacity))
                            .accessibilityLabel("Box row \(r + 1), column \(c + 1), \(game.playerName(owner))")
                    }
                }

                ForEach(0..<engine.lineCount, id: \.self) { line in
                    lineView(line, s: s, point: point)
                }

                ForEach(0...engine.rows, id: \.self) { r in
                    ForEach(0...engine.cols, id: \.self) { c in
                        Circle()
                            .fill(.primary)
                            .frame(width: s * 0.16, height: s * 0.16)
                            .position(point(r, c))
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }
                }
            }
            .frame(width: CGFloat(engine.cols) * s + 2 * margin, height: CGFloat(engine.rows) * s + 2 * margin)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .animation(.easeOut(duration: 0.2), value: engine)
        }
        .aspectRatio((CGFloat(engine.cols) + 2 * Self.marginRatio) / (CGFloat(engine.rows) + 2 * Self.marginRatio), contentMode: .fit)
    }

    @ViewBuilder
    private func lineView(_ line: Int, s: CGFloat, point: (Int, Int) -> CGPoint) -> some View {
        let p = engine.position(of: line)
        let start = point(p.row, p.col)
        let mid = p.horizontal ? CGPoint(x: start.x + s / 2, y: start.y) : CGPoint(x: start.x, y: start.y + s / 2)
        let owner = engine.drawnBy[line]
        let isLast = engine.lastMove == line
        let thickness = s * (isLast ? 0.11 : 0.08)
        let length = s * 0.84

        ZStack {
            Capsule()
                .fill(owner.map { DotsAndBoxesView.color(ofSeat: $0, in: game) } ?? Color.secondary.opacity(0.15))
                .frame(width: p.horizontal ? length : thickness, height: p.horizontal ? thickness : length)
                .shadow(color: isLast ? (owner.map { DotsAndBoxesView.color(ofSeat: $0, in: game) } ?? .clear) : .clear, radius: 6)
        }
        .frame(width: p.horizontal ? s * 0.6 : s * 0.4, height: p.horizontal ? s * 0.4 : s * 0.6)
        .contentShape(Rectangle())
        .position(mid)
        .onTapGesture { game.draw(line) }
        .allowsHitTesting(owner == nil && game.canHumanMove)
        .accessibilityElement()
        .accessibilityLabel(lineLabel(p, owner: owner))
        .accessibilityAddTraits(owner == nil ? .isButton : [])
    }

    private func lineLabel(_ p: (horizontal: Bool, row: Int, col: Int), owner: Int?) -> String {
        let where_ = p.horizontal
            ? "Horizontal line, row \(p.row + 1), columns \(p.col + 1) to \(p.col + 2)"
            : "Vertical line, column \(p.col + 1), rows \(p.row + 1) to \(p.row + 2)"
        return owner.map { "\(where_), drawn by \(game.playerName($0))" } ?? where_
    }
}

/// Small dot grid showing the chosen custom size on the setup screen.
struct BoardSizePreview: View {
    let rows: Int
    let cols: Int

    var body: some View {
        Canvas { ctx, size in
            let d: CGFloat = 5
            // Inset by the dot size so edge dots aren't clipped.
            let step = min((size.width - d) / CGFloat(cols), (size.height - d) / CGFloat(rows))
            let origin = CGPoint(x: (size.width - step * CGFloat(cols)) / 2, y: (size.height - step * CGFloat(rows)) / 2)
            var grid = Path()
            for r in 0...rows {
                grid.move(to: CGPoint(x: origin.x, y: origin.y + CGFloat(r) * step))
                grid.addLine(to: CGPoint(x: origin.x + CGFloat(cols) * step, y: origin.y + CGFloat(r) * step))
            }
            for c in 0...cols {
                grid.move(to: CGPoint(x: origin.x + CGFloat(c) * step, y: origin.y))
                grid.addLine(to: CGPoint(x: origin.x + CGFloat(c) * step, y: origin.y + CGFloat(rows) * step))
            }
            ctx.stroke(grid, with: .color(.secondary.opacity(0.25)), lineWidth: 1)
            for r in 0...rows {
                for c in 0...cols {
                    let p = CGPoint(x: origin.x + CGFloat(c) * step, y: origin.y + CGFloat(r) * step)
                    ctx.fill(Path(ellipseIn: CGRect(x: p.x - d / 2, y: p.y - d / 2, width: d, height: d)), with: .color(.primary))
                }
            }
        }
        .frame(width: 140, height: 160)
        .animation(.default, value: rows * 100 + cols)
    }
}

#Preview {
    NavigationStack { DotsAndBoxesView() }
}

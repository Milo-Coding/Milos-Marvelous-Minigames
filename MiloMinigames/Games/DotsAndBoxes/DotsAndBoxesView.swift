import SwiftUI

struct DotsAndBoxesView: View {
    @State private var game = DotsAndBoxesGame()
    @State private var size = 4
    @State private var vsComputer = true
    @State private var level: DotsAndBoxesAILevel = .medium
    @State private var confirmAbandon = false
    @Environment(\.scenePhase) private var scenePhase

    static let playerColors: [Color] = [.blue, .orange]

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
                    Text("Friend").tag(false)
                }
                .pickerStyle(.segmented)
                if vsComputer {
                    Picker("Difficulty", selection: $level) {
                        ForEach(DotsAndBoxesAILevel.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                }
            }
            Section("Board") {
                Picker("Size", selection: $size) {
                    ForEach(DotsAndBoxesGame.boardSizes, id: \.self) { Text("\($0) × \($0)").tag($0) }
                }
                .pickerStyle(.segmented)
            }
            Section {
                Button {
                    if game.newGameNeedsConfirmation {
                        confirmAbandon = true
                    } else {
                        game.newGame(size: size, opponent: opponent)
                    }
                } label: {
                    Text(game.pendingSave == nil ? "Start" : "Start New Game")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                }
            } footer: {
                Text("Take turns drawing a line between two dots. Close a box to claim it and go again. Most boxes wins.")
            }
        }
        .confirmationDialog("Abandon saved game?", isPresented: Binding(
            get: { confirmAbandon && game.engine == nil }, set: { confirmAbandon = $0 }
        ), titleVisibility: .visible) {
            Button("Start New Game", role: .destructive) {
                game.abandon()
                game.newGame(size: size, opponent: opponent)
            }
        }
    }

    private func summary(of save: DotsAndBoxesGame.Save) -> String {
        let e = save.engine
        let who: String
        switch save.opponent {
        case let .computer(level): who = "vs Computer (\(level.title))"
        case .friend: who = "vs Friend"
        }
        return "\(who) · \(e.rows)×\(e.cols) · \(e.score(of: 0))–\(e.score(of: 1))"
    }

    // MARK: - Playing

    private func playing(_ engine: DotsAndBoxesEngine) -> some View {
        VStack(spacing: 16) {
            HStack(spacing: 12) {
                scoreCard(player: 0, engine: engine)
                scoreCard(player: 1, engine: engine)
            }
            Text(status(engine))
                .font(.headline)
                .foregroundStyle(engine.isFinished ? .primary : Self.playerColors[engine.currentPlayer])
                .contentTransition(.opacity)
                .animation(.default, value: engine.currentPlayer)

            DotsAndBoxesBoardView(game: game, engine: engine)

            Spacer(minLength: 0)
        }
        .padding()
        .overlay {
            if engine.isFinished { endCard(engine) }
        }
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
        .background(Self.playerColors[player].opacity(active ? 0.25 : 0.08), in: RoundedRectangle(cornerRadius: 12))
        .overlay {
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(Self.playerColors[player], lineWidth: active ? 2 : 0)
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
        switch (engine.winner, game.opponent) {
        case (nil, _): title = "It's a Tie"
        case (0, .computer): title = "You Win!"
        case (1, .computer): title = "Computer Wins"
        case let (w?, _): title = "\(game.playerName(w)) Wins!"
        }
        return VStack(spacing: 12) {
            Text(title).font(.largeTitle.bold())
            Text("\(engine.score(of: 0)) – \(engine.score(of: 1))").font(.title2.monospacedDigit()).foregroundStyle(.secondary)
            Button("Play Again") { game.newGame(size: engine.rows, opponent: game.opponent) }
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

    var body: some View {
        GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height)
            let margin = side * 0.06
            let s = (side - 2 * margin) / CGFloat(engine.cols)
            let point = { (r: Int, c: Int) in CGPoint(x: margin + CGFloat(c) * s, y: margin + CGFloat(r) * s) }

            ZStack(alignment: .topLeading) {
                ForEach(0..<(engine.rows * engine.cols), id: \.self) { box in
                    if let owner = engine.owners[box] {
                        let r = box / engine.cols, c = box % engine.cols
                        let color = DotsAndBoxesView.playerColors[owner]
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
            .frame(width: side, height: side)
            .animation(.easeOut(duration: 0.2), value: engine)
        }
        .aspectRatio(1, contentMode: .fit)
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
                .fill(owner.map { DotsAndBoxesView.playerColors[$0] } ?? Color.secondary.opacity(0.15))
                .frame(width: p.horizontal ? length : thickness, height: p.horizontal ? thickness : length)
                .shadow(color: isLast ? (owner.map { DotsAndBoxesView.playerColors[$0] } ?? .clear) : .clear, radius: 6)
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

#Preview {
    NavigationStack { DotsAndBoxesView() }
}

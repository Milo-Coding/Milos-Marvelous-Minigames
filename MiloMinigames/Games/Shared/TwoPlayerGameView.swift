import SwiftUI

/// Player 1 / You is blue, Player 2 / the computer is orange, in every
/// two-player game.
enum PlayerColors {
    static let all: [Color] = [.blue, .orange]
    static func of(player: Int) -> Color { all[player] }
}

/// Who goes first, shared by every two-player setup screen.
struct FirstMoveSection: View {
    @Binding var firstMove: FirstMove
    let vsComputer: Bool

    var body: some View {
        Section {
            Picker("First Move", selection: $firstMove) {
                ForEach(FirstMove.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
        } header: {
            Text("First Move")
        } footer: {
            switch firstMove {
            case .first: Text(vsComputer ? "You go first." : "Player 1 goes first.")
            case .second: Text(vsComputer ? "The computer goes first." : "Player 2 goes first.")
            case .random: Text("A coin flip decides, every game.")
            }
        }
    }
}

/// The screens every two-player board game shares: a setup form (resume,
/// opponent, start), the player chips and turn status above the board, and
/// the end card. Each game supplies only its board and piece marker.
struct TwoPlayerGameView<Engine: TwoPlayerEngine, Board: View, Marker: View>: View {
    let title: String
    let rules: String
    @State var session: TwoPlayerSession<Engine>
    let makeEngine: () -> Engine
    /// Short progress text for the Resume button (e.g. "Move 7").
    let progress: (Engine) -> String
    /// The piece a seat plays with, drawn in that player's color.
    @ViewBuilder let marker: (_ seat: Int, _ color: Color) -> Marker
    @ViewBuilder let board: (TwoPlayerSession<Engine>, Engine) -> Board

    @AppStorage private var vsComputer: Bool
    @AppStorage private var level: AILevel
    @AppStorage private var firstMove: FirstMove
    @State private var confirmAbandon = false
    @Environment(\.scenePhase) private var scenePhase

    init(
        title: String,
        rules: String,
        session: TwoPlayerSession<Engine>,
        makeEngine: @escaping () -> Engine,
        progress: @escaping (Engine) -> String,
        @ViewBuilder marker: @escaping (_ seat: Int, _ color: Color) -> Marker,
        @ViewBuilder board: @escaping (TwoPlayerSession<Engine>, Engine) -> Board
    ) {
        self.title = title
        self.rules = rules
        _session = State(initialValue: session)
        self.makeEngine = makeEngine
        self.progress = progress
        self.marker = marker
        self.board = board
        _vsComputer = AppStorage(wrappedValue: true, "\(session.gameID).vsComputer")
        _level = AppStorage(wrappedValue: .medium, "\(session.gameID).aiLevel")
        _firstMove = AppStorage(wrappedValue: .first, "\(session.gameID).firstMove")
    }

    var body: some View {
        Group {
            if let engine = session.engine {
                playing(engine)
            } else {
                setup
            }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if session.engine != nil {
                Button("New Game") {
                    if session.newGameNeedsConfirmation { confirmAbandon = true } else { session.abandon() }
                }
            }
        }
        .confirmationDialog("Abandon current game?", isPresented: Binding(
            get: { confirmAbandon && session.engine != nil }, set: { confirmAbandon = $0 }
        ), titleVisibility: .visible) {
            Button("Abandon Game", role: .destructive) { session.abandon() }
        } message: {
            Text("This game will be lost.")
        }
        .onAppear { session.loadSave() }
        .onDisappear { session.persist() }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { session.persist() }
        }
    }

    // MARK: - Setup

    private var opponent: TwoPlayerOpponent { vsComputer ? .computer(level) : .friend }

    private func start() {
        session.newGame(makeEngine(), opponent: opponent, firstMove: firstMove)
    }

    private var setup: some View {
        Form {
            if let save = session.pendingSave {
                Section {
                    Button {
                        session.resumeSave()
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
                        ForEach(AILevel.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                }
            }
            FirstMoveSection(firstMove: $firstMove, vsComputer: vsComputer)
            Section {
                Button {
                    if session.newGameNeedsConfirmation { confirmAbandon = true } else { start() }
                } label: {
                    Text(session.pendingSave == nil ? "Start" : "Start New Game")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                }
            } footer: {
                Text(rules)
            }
        }
        .confirmationDialog("Abandon saved game?", isPresented: Binding(
            get: { confirmAbandon && session.engine == nil }, set: { confirmAbandon = $0 }
        ), titleVisibility: .visible) {
            Button("Start New Game", role: .destructive) {
                session.abandon()
                start()
            }
        }
    }

    private func summary(of save: TwoPlayerSession<Engine>.Save) -> String {
        let who: String
        switch save.opponent {
        case let .computer(level): who = "vs Computer (\(level.title))"
        case .friend: who = "2 Players"
        }
        return "\(who) · \(progress(save.engine))"
    }

    // MARK: - Playing

    private func playing(_ engine: Engine) -> some View {
        VStack(spacing: 16) {
            HStack(spacing: 12) {
                playerChip(seat: session.player1Seat, engine: engine)
                playerChip(seat: 1 - session.player1Seat, engine: engine)
            }
            Text(session.status)
                .font(.headline)
                .foregroundStyle(engine.isFinished ? .primary : PlayerColors.of(player: session.player(ofSeat: engine.currentPlayer)))
                .contentTransition(.opacity)
                .animation(.default, value: engine.currentPlayer)

            board(session, engine)

            Spacer(minLength: 0)
        }
        .padding()
        .overlay {
            if engine.isFinished { endCard(engine) }
        }
    }

    private func playerChip(seat: Int, engine: Engine) -> some View {
        let player = session.player(ofSeat: seat)
        let color = PlayerColors.of(player: player)
        let active = !engine.isFinished && engine.currentPlayer == seat
        return HStack(spacing: 8) {
            marker(seat, color).frame(width: 22, height: 22)
            Text(session.name(ofSeat: seat)).font(.headline)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(color.opacity(active ? 0.25 : 0.08), in: RoundedRectangle(cornerRadius: 12))
        .overlay {
            RoundedRectangle(cornerRadius: 12).strokeBorder(color, lineWidth: active ? 2 : 0)
        }
        .animation(.default, value: active)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    private func endCard(_ engine: Engine) -> some View {
        VStack(spacing: 12) {
            Text(session.resultTitle).font(.largeTitle.bold())
            Button("Play Again") { session.newGame(makeEngine(), opponent: session.opponent, firstMove: session.firstMove) }
                .buttonStyle(.borderedProminent)
            Button("Change Settings") { session.abandon() }
        }
        .padding(32)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 24))
        .shadow(radius: 20)
    }
}

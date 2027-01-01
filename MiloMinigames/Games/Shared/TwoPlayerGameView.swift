import SwiftUI

/// Player 1 / You is blue, Player 2 / the computer is orange, in every
/// two-player game.
enum PlayerColors {
    static let all: [Color] = [.blue, .orange]
    static func of(player: Int) -> Color { all[player] }
}

extension View {
    /// Turns the view upside down for Player 2's turn when flipping is on.
    func flippedForTurn(_ flipped: Bool) -> some View {
        rotationEffect(.degrees(flipped ? 180 : 0))
            .animation(.easeInOut(duration: 0.4), value: flipped)
    }
}

/// What a two-player game is played on: its color and the scene around it.
struct TableLook {
    let tint: Color
    let backdrop: AnyView

    @MainActor static let wood = TableLook(tint: Color(red: 0.62, green: 0.34, blue: 0.14), backdrop: AnyView(WoodBackdrop()))
    @MainActor static let paper = TableLook(tint: Color(red: 0.32, green: 0.36, blue: 0.8), backdrop: AnyView(PaperBackdrop()))
}

/// The screens every two-player board game shares: the start screen, the
/// player chips and turn status above the board, Pause, and the end card.
/// Each game supplies only its board and piece marker.
struct TwoPlayerGameView<Engine: TwoPlayerEngine, Options: View, Board: View, Marker: View>: View {
    let title: String
    let rules: String
    let look: TableLook
    @State var session: TwoPlayerSession<Engine>
    let makeEngine: () -> Engine
    /// A fresh board like the one just played.
    let remake: (Engine) -> Engine
    /// Short progress text for the Resume button (e.g. "Move 7").
    let progress: (Engine) -> String
    /// Points to show on a seat's chip, in games that keep score.
    let score: ((Engine, _ seat: Int) -> Int)?
    /// Whether "Flip board each turn" turns the board too, or only the header
    /// (Four in a Row, where an upside-down board would make discs fall up).
    let flipsBoard: Bool
    /// The piece a seat plays with, in that player's color.
    @ViewBuilder let marker: (_ seat: Int, _ player: Int) -> Marker
    /// Choices of the game's own, such as the board's size.
    @ViewBuilder let options: Options
    @ViewBuilder let board: (TwoPlayerSession<Engine>, Engine) -> Board

    @AppStorage private var vsComputer: Bool
    @AppStorage private var level: AILevel
    @AppStorage private var firstMove: FirstMove
    @AppStorage private var flipEachTurn: Bool
    @State private var isPaused = false
    @State private var showsResult = false
    @Environment(\.scenePhase) private var scenePhase

    init(
        title: String,
        rules: String,
        look: TableLook,
        session: TwoPlayerSession<Engine>,
        makeEngine: @escaping () -> Engine,
        remake: ((Engine) -> Engine)? = nil,
        progress: @escaping (Engine) -> String,
        score: ((Engine, Int) -> Int)? = nil,
        flipsBoard: Bool = true,
        @ViewBuilder marker: @escaping (_ seat: Int, _ player: Int) -> Marker,
        @ViewBuilder options: () -> Options,
        @ViewBuilder board: @escaping (TwoPlayerSession<Engine>, Engine) -> Board
    ) {
        self.title = title
        self.rules = rules
        self.look = look
        _session = State(initialValue: session)
        self.makeEngine = makeEngine
        self.remake = remake ?? { _ in makeEngine() }
        self.progress = progress
        self.score = score
        self.flipsBoard = flipsBoard
        self.marker = marker
        self.options = options()
        self.board = board
        _vsComputer = AppStorage(wrappedValue: true, "\(session.gameID).vsComputer")
        _level = AppStorage(wrappedValue: .medium, "\(session.gameID).aiLevel")
        _firstMove = AppStorage(wrappedValue: .first, "\(session.gameID).firstMove")
        _flipEachTurn = AppStorage(wrappedValue: false, "\(session.gameID).flipBoard")
    }

    var body: some View {
        Group {
            if let engine = session.engine {
                playing(engine)
            } else {
                RunStartView(gameID: session.gameID, title: title, tint: look.tint, rules: rules, best: 0,
                             saved: session.pendingSave.map(summary), isCompact: true, onResume: session.resumeSave, onPlay: start) { choices }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { look.backdrop.ignoresSafeArea() }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .pauseMenu(isPaused: $isPaused, canPause: session.engine.map { !$0.isFinished } ?? false, tint: look.tint,
                   summary: session.engine.map(progress) ?? "", rules: rules, onRestart: restart, restartLosesRun: session.engine?.hasStarted ?? false)
        .onAppear { session.loadSave() }
        .onDisappear { session.persist() }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { session.persist() }
        }
    }

    // MARK: - Start screen

    private func start() {
        session.newGame(makeEngine(), opponent: vsComputer ? .computer(level) : .friend, firstMove: firstMove)
    }

    /// A new game with the same settings.
    private func restart() {
        guard let engine = session.engine else { return }
        session.newGame(remake(engine), opponent: session.opponent, firstMove: session.firstMove)
    }

    @ViewBuilder private var choices: some View {
        OptionCard(title: "Opponent", note: vsComputer ? session.record(level).played > 0 ? "On \(level.title): \(session.record(level).text)" : nil : nil) {
            ToyPicker(options: [(true, "Computer"), (false, "2 Players")], selection: $vsComputer, tint: look.tint)
            if vsComputer {
                ToyPicker(options: AILevel.allCases.map { ($0, $0.title) }, selection: $level, tint: look.tint)
            } else {
                Toggle(flipsBoard ? "Turn the board to face each player" : "Turn the names to face each player", isOn: $flipEachTurn)
                    .tint(look.tint)
            }
        }
        OptionCard(title: "Goes First") {
            ToyPicker(options: [(.first, vsComputer ? "You" : "Player 1"), (.second, vsComputer ? "Computer" : "Player 2"), (.random, "Coin Flip")],
                      selection: $firstMove, tint: look.tint)
        }
        options
    }

    private func summary(of save: TwoPlayerSession<Engine>.Save) -> String {
        let who = switch save.opponent {
        case let .computer(level): "vs Computer (\(level.title))"
        case .friend: "2 Players"
        }
        return "\(who) · \(progress(save.engine))"
    }

    // MARK: - Playing

    /// Player 2 is up in a 2 Players game with flipping on. A finished game
    /// stays upright, whoever made the last move.
    private func isFlipped(_ engine: Engine) -> Bool {
        flipEachTurn && !session.vsComputer && !engine.isFinished && session.player(ofSeat: engine.currentPlayer) == 1
    }

    private func playing(_ engine: Engine) -> some View {
        let flipped = isFlipped(engine)
        return VStack(spacing: 16) {
            VStack(spacing: 12) {
                HStack(spacing: 12) {
                    playerChip(seat: session.player1Seat, engine: engine)
                    playerChip(seat: 1 - session.player1Seat, engine: engine)
                }
                Text(session.status)
                    .font(.system(.headline, design: .rounded, weight: .bold))
                    .contentTransition(.opacity)
                    .padding(.horizontal, 16).padding(.vertical, 6)
                    .background(.regularMaterial, in: Capsule())
                    .animation(.default, value: session.status)
            }
            .flippedForTurn(!flipsBoard && flipped)

            Spacer(minLength: 0)
            board(session, engine)
            Spacer(minLength: 0)
        }
        .padding()
        .flippedForTurn(flipsBoard && flipped)
        .accessibilityHidden(showsResult)
        .overlay { if showsResult && engine.isFinished { endCard(engine) } }
        .task(id: engine.isFinished) {
            showsResult = false
            guard engine.isFinished else { return }
            try? await Task.sleep(for: .seconds(1.1))
            if !Task.isCancelled { withAnimation { showsResult = true } }
        }
    }

    private func playerChip(seat: Int, engine: Engine) -> some View {
        let player = session.player(ofSeat: seat)
        let color = PlayerColors.of(player: player)
        let active = !engine.isFinished && engine.currentPlayer == seat
        return HStack(spacing: 8) {
            marker(seat, player).frame(width: 26, height: 26)
            Text(session.name(ofSeat: seat)).lineLimit(1).minimumScaleFactor(0.7)
            if let score {
                Spacer(minLength: 0)
                Text("\(score(engine, seat))").font(.system(.title, design: .rounded, weight: .heavy).monospacedDigit()).contentTransition(.numericText())
            }
        }
        .font(.system(.headline, design: .rounded, weight: .bold))
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, minHeight: 48)
        .background(color.opacity(active ? 0.3 : 0), in: RoundedRectangle(cornerRadius: 16))
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
        .overlay { RoundedRectangle(cornerRadius: 16).strokeBorder(color, lineWidth: active ? 3 : 0) }
        .scaleEffect(active ? 1 : 0.95)
        .animation(.spring(duration: 0.3), value: active)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    private func endCard(_ engine: Engine) -> some View {
        ToyCard {
            Text(session.resultTitle).font(.system(.largeTitle, design: .rounded, weight: .heavy)).minimumScaleFactor(0.6).lineLimit(1)
            if let score {
                Text("\(score(engine, session.player1Seat)) – \(score(engine, 1 - session.player1Seat))")
                    .font(.system(size: 44, weight: .heavy, design: .rounded).monospacedDigit()).foregroundStyle(look.tint)
            }
            if case let .computer(level) = session.opponent {
                Text("On \(level.title): \(session.record(level).text)").foregroundStyle(.secondary).multilineTextAlignment(.center).padding(.bottom, 4)
            }
            Button(action: restart) { Label("Play Again", systemImage: "arrow.counterclockwise") }.buttonStyle(ToyButtonStyle(tint: look.tint))
            Button(action: session.showStart) { Label("Done", systemImage: "house.fill") }.buttonStyle(ToyButtonStyle(kind: .plain))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { Color.black.opacity(0.35).ignoresSafeArea() }
        .transition(.opacity)
        .onAppear {
            let lost = session.vsComputer && engine.winner.map(session.player(ofSeat:)) == 1
            (lost ? Sound.lose : engine.winner == nil ? .tap : .win).play()
        }
    }
}

extension TwoPlayerGameView where Options == EmptyView {
    init(title: String, rules: String, look: TableLook, session: TwoPlayerSession<Engine>, makeEngine: @escaping () -> Engine,
         progress: @escaping (Engine) -> String, flipsBoard: Bool = true,
         @ViewBuilder marker: @escaping (_ seat: Int, _ player: Int) -> Marker,
         @ViewBuilder board: @escaping (TwoPlayerSession<Engine>, Engine) -> Board) {
        self.init(title: title, rules: rules, look: look, session: session, makeEngine: makeEngine, progress: progress, flipsBoard: flipsBoard,
                  marker: marker, options: { EmptyView() }, board: board)
    }
}

import Foundation
import Observation

/// How strong the computer opponent plays.
enum AILevel: String, CaseIterable, Codable, Sendable, Identifiable {
    case easy, medium, hard
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
}

enum TwoPlayerOpponent: Codable, Hashable, Sendable {
    case computer(AILevel)
    case friend
}

/// Who starts a two-player game: Player 1 (You), Player 2 (the computer),
/// or a coin flip for every new game.
enum FirstMove: String, CaseIterable, Codable, Sendable, Identifiable {
    case first, second, random
    var id: String { rawValue }
    var title: String { rawValue.capitalized }

    /// The seat Player 1 sits in; seat 0 moves first.
    func player1Seat<G: RandomNumberGenerator>(using rng: inout G) -> Int {
        switch self {
        case .first: 0
        case .second: 1
        case .random: Int.random(in: 0...1, using: &rng)
        }
    }

    func player1Seat() -> Int {
        var rng = SystemRandomNumberGenerator()
        return player1Seat(using: &rng)
    }
}

/// A two-player engine. Seat 0 always moves first; who sits in which seat is
/// the session's business, not the engine's.
protocol TwoPlayerEngine: TurnBasedEngine where PlayerID == Int {
    /// At least one move has been played.
    var hasStarted: Bool { get }
    /// The winning seat; nil while playing or on a draw.
    var winner: Int? { get }
    /// Play is paused on a question for the players (Mills' draw offer);
    /// nobody, the computer included, can move until it's answered.
    var isAwaitingDecision: Bool { get }
    /// What the move that led here from `old` sounds like.
    func moveSound(from old: Self) -> Sound
}

extension TwoPlayerEngine {
    var isAwaitingDecision: Bool { false }
    func moveSound(from old: Self) -> Sound { .bump }
}

/// UI-side state for any two-player board game: the opponent, which seat
/// Player 1 (or "You") sits in, running the computer's turns off the main
/// thread, and the save slot.
///
/// "Player 1" is always the person (vs the computer) or the first friend; the
/// engine's seats are about move order only.
@MainActor
@Observable
final class TwoPlayerSession<Engine: TwoPlayerEngine> {
    struct Save: Codable, Equatable {
        var engine: Engine
        var opponent: TwoPlayerOpponent
        /// The seat Player 1 sits in (0 = moves first).
        var player1Seat: Int
        /// The choice that set `player1Seat`, so Play Again can redraw Random.
        var firstMove: FirstMove

        init(engine: Engine, opponent: TwoPlayerOpponent, player1Seat: Int, firstMove: FirstMove) {
            self.engine = engine
            self.opponent = opponent
            self.player1Seat = player1Seat
            self.firstMove = firstMove
        }

        /// Early Dots and Boxes saves had no seat: Player 1 always went first.
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            engine = try c.decode(Engine.self, forKey: .engine)
            opponent = try c.decode(TwoPlayerOpponent.self, forKey: .opponent)
            player1Seat = try c.decodeIfPresent(Int.self, forKey: .player1Seat) ?? 0
            firstMove = try c.decodeIfPresent(FirstMove.self, forKey: .firstMove) ?? .first
        }
    }

    typealias ChooseMove = @Sendable (Engine, AILevel, UInt64) -> Engine.Move

    let gameID: String
    private let store: SaveStore
    private let records: RecordStore
    private let chooseMove: ChooseMove
    /// Pause before the computer moves, so its move is visible. Zero in tests.
    private let aiDelay: Duration

    private(set) var engine: Engine?
    private(set) var opponent: TwoPlayerOpponent = .computer(.medium)
    private(set) var player1Seat = 0
    private(set) var firstMove: FirstMove = .first
    /// A saved game found on disk, offered to resume before play starts.
    private(set) var pendingSave: Save?
    private(set) var isThinking = false
    /// The finished game is already in the record.
    private var isRecorded = false
    private var aiTask: Task<Void, Never>?
    private var aiGeneration = 0

    init(gameID: String, store: SaveStore = .shared, records: RecordStore = .shared, aiDelay: Duration = .milliseconds(450), chooseMove: @escaping ChooseMove) {
        self.gameID = gameID
        self.store = store
        self.records = records
        self.aiDelay = aiDelay
        self.chooseMove = chooseMove
    }

    // MARK: - Lifecycle

    func loadSave() {
        guard engine == nil else { return }
        pendingSave = store.load(Save.self, for: gameID)
    }

    /// Starting over now would throw away real progress.
    var newGameNeedsConfirmation: Bool {
        (engine ?? pendingSave?.engine).map { $0.hasStarted && !$0.isFinished } ?? false
    }

    /// Starts a game; a Random first move is drawn here, fresh every game.
    func newGame(_ engine: Engine, opponent: TwoPlayerOpponent, firstMove: FirstMove = .first) {
        newGame(engine, opponent: opponent, firstMove: firstMove, player1Seat: firstMove.player1Seat())
    }

    /// Starts a game with Player 1 in a given seat (tests use this to pin Random).
    func newGame(_ engine: Engine, opponent: TwoPlayerOpponent, firstMove: FirstMove, player1Seat: Int) {
        stopAI()
        pendingSave = nil
        self.opponent = opponent
        self.firstMove = firstMove
        self.player1Seat = player1Seat
        self.engine = engine
        isRecorded = false
        persist()
        startAIIfNeeded()
    }

    func resumeSave() {
        guard let save = pendingSave else { return }
        stopAI()
        pendingSave = nil
        opponent = save.opponent
        player1Seat = save.player1Seat
        firstMove = save.firstMove
        engine = save.engine
        isRecorded = false
        startAIIfNeeded()
    }

    /// Back to the start screen, after a game.
    func showStart() {
        stopAI()
        engine = nil
        loadSave()
    }

    // MARK: - Seats and players

    /// 0 for Player 1 / You, 1 for Player 2 / the computer.
    func player(ofSeat seat: Int) -> Int { seat == player1Seat ? 0 : 1 }

    var vsComputer: Bool {
        if case .computer = opponent { true } else { false }
    }

    static func name(ofPlayer player: Int, opponent: TwoPlayerOpponent) -> String {
        switch opponent {
        case .computer: player == 0 ? "You" : "Computer"
        case .friend: "Player \(player + 1)"
        }
    }

    func name(ofSeat seat: Int) -> String { Self.name(ofPlayer: player(ofSeat: seat), opponent: opponent) }

    var isComputerTurn: Bool {
        guard vsComputer, let engine, !engine.isFinished, !engine.isAwaitingDecision else { return false }
        return player(ofSeat: engine.currentPlayer) == 1
    }

    var canHumanMove: Bool {
        guard let engine, !engine.isFinished, !engine.isAwaitingDecision else { return false }
        return !isComputerTurn && !isThinking
    }

    /// "Your turn", "Computer is thinking…", "Player 2's turn", or "Game over".
    var status: String {
        guard let engine else { return "" }
        if engine.isFinished { return "Game over" }
        if isComputerTurn { return "Computer is thinking…" }
        if vsComputer { return "Your turn" }
        return "\(name(ofSeat: engine.currentPlayer))'s turn"
    }

    /// Headline for the end card.
    var resultTitle: String {
        guard let engine, engine.isFinished else { return "" }
        guard let w = engine.winner else { return "It's a Draw" }
        if vsComputer { return player(ofSeat: w) == 0 ? "You Win!" : "Computer Wins" }
        return "\(name(ofSeat: w)) Wins!"
    }

    // MARK: - Moves

    /// Plays a human move. Returns false (and changes nothing) if it's not the
    /// human's turn or the move is illegal.
    @discardableResult
    func play(_ move: Engine.Move) -> Bool {
        guard canHumanMove, var engine else { return false }
        guard (try? engine.apply(move)) != nil else { return false }
        self.engine.map { engine.moveSound(from: $0) }?.play()
        self.engine = engine
        persist()
        startAIIfNeeded()
        return true
    }

    /// Changes the game outside a move (answering Mills' draw offer), then
    /// saves and lets the computer play if it's now its turn.
    func update(_ change: (inout Engine) -> Void) {
        guard var engine else { return }
        change(&engine)
        self.engine = engine
        persist()
        startAIIfNeeded()
    }

    func startAIIfNeeded() {
        guard isComputerTurn, aiTask == nil else { return }
        let generation = aiGeneration
        aiTask = Task { await runAI(generation: generation) }
    }

    private func stopAI() {
        aiTask?.cancel()
        aiTask = nil
        aiGeneration += 1
        isThinking = false
    }

    private func runAI(generation: Int) async {
        isThinking = true
        defer {
            if generation == aiGeneration {
                isThinking = false
                aiTask = nil
            }
        }
        while generation == aiGeneration, isComputerTurn, case let .computer(level) = opponent, let current = engine {
            try? await Task.sleep(for: aiDelay)
            guard !Task.isCancelled, generation == aiGeneration else { return }
            let choose = chooseMove
            let seed = UInt64.random(in: .min ... .max)
            let move = await Task.detached(priority: .userInitiated) { choose(current, level, seed) }.value
            guard !Task.isCancelled, generation == aiGeneration, engine == current else { return }
            var next = current
            guard (try? next.apply(move)) != nil else { return }
            next.moveSound(from: current).play()
            engine = next
            persist()
        }
    }

    /// Waits for the computer to finish its turn (used by tests).
    func waitForComputer() async {
        await aiTask?.value
    }

    // MARK: - Saving

    /// The record against the computer on a level.
    func record(_ level: AILevel) -> WinRecord { records.record(for: gameID, level) }

    /// Writes the current game. Once it's finished, clears the slot and adds
    /// the result to the record.
    func persist() {
        guard let engine else { return }
        if engine.isFinished {
            store.delete(gameID)
            guard !isRecorded else { return }
            isRecorded = true
            if case let .computer(level) = opponent {
                records.add(engine.winner.map { player(ofSeat: $0) == 0 ? .won : .lost } ?? .drawn, for: gameID, level)
            }
        } else {
            store.save(Save(engine: engine, opponent: opponent, player1Seat: player1Seat, firstMove: firstMove), for: gameID)
        }
    }
}

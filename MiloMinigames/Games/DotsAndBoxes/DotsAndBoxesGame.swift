import Foundation
import Observation

enum DotsAndBoxesOpponent: Codable, Hashable, Sendable {
    case computer(DotsAndBoxesAILevel)
    case friend
}

/// UI-side state for a Dots and Boxes session: whose turn it is, running the
/// computer's moves off the main thread, and the save slot.
@MainActor
@Observable
final class DotsAndBoxesGame {
    static let gameID = "dotsAndBoxes"
    /// The quick-pick board; anything else is a custom size.
    static let standardSize = 4
    static let minSize = 2

    struct Save: Codable, Equatable {
        var engine: DotsAndBoxesEngine
        var opponent: DotsAndBoxesOpponent
    }

    private let store: SaveStore
    /// Pause before the computer moves, so its move is visible. Zero in tests.
    private let aiDelay: Duration

    private(set) var engine: DotsAndBoxesEngine?
    private(set) var opponent: DotsAndBoxesOpponent = .computer(.medium)
    /// A saved game found on disk, offered to resume before play starts.
    private(set) var pendingSave: Save?
    private(set) var isThinking = false
    private var aiTask: Task<Void, Never>?
    private var aiGeneration = 0

    init(store: SaveStore = .shared, aiDelay: Duration = .milliseconds(450)) {
        self.store = store
        self.aiDelay = aiDelay
    }

    // MARK: - Lifecycle

    func loadSave() {
        guard engine == nil else { return }
        pendingSave = store.load(Save.self, for: Self.gameID)
    }

    /// Starting over now would throw away real progress.
    var newGameNeedsConfirmation: Bool {
        (engine ?? pendingSave?.engine).map { $0.hasStarted && !$0.isFinished } ?? false
    }

    func newGame(rows: Int, cols: Int, opponent: DotsAndBoxesOpponent) {
        stopAI()
        pendingSave = nil
        self.opponent = opponent
        engine = DotsAndBoxesEngine(rows: rows, cols: cols)
        persist()
    }

    func resumeSave() {
        guard let save = pendingSave else { return }
        stopAI()
        pendingSave = nil
        opponent = save.opponent
        engine = save.engine
        startAIIfNeeded()
    }

    /// Back to the setup screen; the current game is discarded.
    func abandon() {
        stopAI()
        engine = nil
        pendingSave = nil
        store.delete(Self.gameID)
    }

    // MARK: - Turns

    func playerName(_ player: Int) -> String {
        switch opponent {
        case .computer: player == 0 ? "You" : "Computer"
        case .friend: "Player \(player + 1)"
        }
    }

    /// Letter shown inside a claimed box.
    func playerInitial(_ player: Int) -> String {
        switch opponent {
        case .computer: player == 0 ? "Y" : "C"
        case .friend: "\(player + 1)"
        }
    }

    var isComputerTurn: Bool {
        guard case .computer = opponent, let engine, !engine.isFinished else { return false }
        return engine.currentPlayer == 1
    }

    var canHumanMove: Bool {
        guard let engine, !engine.isFinished else { return false }
        return !isComputerTurn && !isThinking
    }

    func draw(_ line: Int) {
        guard canHumanMove, var engine else { return }
        guard (try? engine.draw(line)) != nil else { return }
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
            let ai = DotsAndBoxesAI(level: level, seed: .random(in: .min ... .max))
            let move = await Task.detached(priority: .userInitiated) { ai.move(in: current) }.value
            guard !Task.isCancelled, generation == aiGeneration, engine == current else { return }
            var next = current
            guard (try? next.draw(move)) != nil else { return }
            engine = next
            persist()
        }
    }

    /// Waits for the computer to finish its turn (used by tests).
    func waitForComputer() async {
        await aiTask?.value
    }

    // MARK: - Saving

    /// Writes the current game, or clears the slot once it's finished.
    func persist() {
        guard let engine else { return }
        if engine.isFinished {
            store.delete(Self.gameID)
        } else {
            store.save(Save(engine: engine, opponent: opponent), for: Self.gameID)
        }
    }
}

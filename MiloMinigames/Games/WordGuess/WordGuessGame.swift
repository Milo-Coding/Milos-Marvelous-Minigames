import SwiftUI
import Observation

/// Word Guess results on one difficulty.
struct WordGuessStats: Codable, Equatable, Sendable {
    var played = 0
    var won = 0
    /// Wins in a row up to the last game.
    var winRun = 0
    var longestWinRun = 0

    var winPercent: Int { played == 0 ? 0 : Int((Double(won) / Double(played) * 100).rounded()) }

    mutating func record(won didWin: Bool) {
        played += 1
        if didWin {
            won += 1
            winRun += 1
            longestWinRun = max(longestWinRun, winRun)
        } else {
            winRun = 0
        }
    }
}

/// Where Word Guess keeps its stats, one entry per difficulty.
struct WordGuessStatsStore {
    let defaults: UserDefaults

    static var shared: WordGuessStatsStore { WordGuessStatsStore(defaults: .standard) }

    private func key(_ d: PuzzleDifficulty) -> String { "wordGuess.stats.\(d.rawValue)" }

    func stats(_ d: PuzzleDifficulty) -> WordGuessStats {
        defaults.data(forKey: key(d)).flatMap { try? JSONDecoder().decode(WordGuessStats.self, from: $0) } ?? WordGuessStats()
    }

    @discardableResult
    func record(won: Bool, _ d: PuzzleDifficulty) -> WordGuessStats {
        var s = stats(d)
        s.record(won: won)
        if let data = try? JSONEncoder().encode(s) { defaults.set(data, forKey: key(d)) }
        return s
    }
}

/// UI-side state for Word Guess: typing, the shake and message for a
/// rejected guess, stats and the save slot.
@MainActor
@Observable
final class WordGuessGame {
    static let gameID = "wordGuess"

    private let store: SaveStore
    private let statsStore: WordGuessStatsStore
    private let words: WordList
    private(set) var engine: WordGuessEngine?
    private(set) var pendingSave: WordGuessEngine?
    /// Counts rejected guesses, to shake the row.
    private(set) var shakes = 0
    /// A short note about a rejected guess.
    private(set) var message: String?
    /// The finished game's stats, shown on the end card.
    private(set) var finalStats: WordGuessStats?
    @ObservationIgnored private var messageTask: Task<Void, Never>?

    init(store: SaveStore = .shared, stats: WordGuessStatsStore = .shared, words: WordList = .bundled) {
        self.store = store
        self.statsStore = stats
        self.words = words
    }

    func loadSave() {
        guard engine == nil else { return }
        pendingSave = store.load(WordGuessEngine.self, for: Self.gameID)
    }

    var newGameNeedsConfirmation: Bool {
        (engine ?? pendingSave).map { $0.hasStarted && !$0.isFinished } ?? false
    }

    func newGame(_ difficulty: PuzzleDifficulty) {
        start(WordGuessEngine(difficulty: difficulty, seed: .random(in: .min ... .max), words: words))
        persist()
    }

    func resumeSave() {
        guard let save = pendingSave else { return }
        start(save)
    }

    private func start(_ e: WordGuessEngine) {
        pendingSave = nil
        message = nil
        finalStats = e.isOver ? statsStore.stats(e.difficulty) : nil
        engine = e
    }

    func abandon() {
        engine = nil
        pendingSave = nil
        message = nil
        store.delete(Self.gameID)
    }

    func stats(_ d: PuzzleDifficulty) -> WordGuessStats { statsStore.stats(d) }

    // MARK: - Play

    func type(_ letter: Character) {
        guard var engine else { return }
        engine.type(letter)
        self.engine = engine
        persist()
    }

    func deleteLetter() {
        guard var engine else { return }
        engine.deleteLetter()
        self.engine = engine
        persist()
    }

    func submit() {
        guard var engine, !engine.isOver else { return }
        switch engine.submit(words: words) {
        case .accepted:
            self.engine = engine
            if engine.isOver {
                finalStats = statsStore.record(won: engine.isWon, engine.difficulty)
            }
            persist()
        case .tooShort:
            reject("Not enough letters")
        case .notAWord:
            reject("Not in word list")
        }
    }

    private func reject(_ text: String) {
        shakes += 1
        message = text
        messageTask?.cancel()
        messageTask = Task {
            try? await Task.sleep(for: .seconds(1.4))
            guard !Task.isCancelled else { return }
            message = nil
        }
    }

    /// Writes the current game, or clears the slot once it's over.
    func persist() {
        guard let engine else { return }
        if engine.isFinished {
            store.delete(Self.gameID)
        } else {
            store.save(engine, for: Self.gameID)
        }
    }
}

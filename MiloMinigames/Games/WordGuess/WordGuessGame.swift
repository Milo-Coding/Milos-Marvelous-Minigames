import SwiftUI
import Observation

/// Word Guess results for one word length.
struct WordGuessStats: Codable, Equatable, Sendable {
    var played = 0
    var won = 0
    /// Wins in a row up to the last game.
    var winRun = 0
    var longestWinRun = 0
    /// Wins by the number of tries they took. Optional so older stats load.
    private(set) var tries: [Int]?

    /// Wins in `n` tries.
    func wins(in n: Int) -> Int { tries?[n - 1] ?? 0 }

    var winPercent: Int { played == 0 ? 0 : Int((Double(won) / Double(played) * 100).rounded()) }

    /// Adds a game, won in some number of tries or lost.
    mutating func record(wonIn n: Int?) {
        played += 1
        if let n {
            var all = tries ?? Array(repeating: 0, count: WordGuessEngine.maxGuesses)
            all[n - 1] += 1
            tries = all
            won += 1
            winRun += 1
            longestWinRun = max(longestWinRun, winRun)
        } else {
            winRun = 0
        }
    }
}

/// Where Word Guess keeps its stats, one entry per word length.
struct WordGuessStatsStore {
    let defaults: UserDefaults

    static var shared: WordGuessStatsStore { WordGuessStatsStore(defaults: .standard) }

    /// The names go back to when the lengths were called difficulties.
    private func key(_ length: Int) -> String { "wordGuess.stats.\([4: "easy", 5: "medium", 6: "hard"][length] ?? "\(length)")" }

    func stats(_ length: Int) -> WordGuessStats {
        defaults.data(forKey: key(length)).flatMap { try? JSONDecoder().decode(WordGuessStats.self, from: $0) } ?? WordGuessStats()
    }

    @discardableResult
    func record(wonIn n: Int?, _ length: Int) -> WordGuessStats {
        var s = stats(length)
        s.record(wonIn: n)
        if let data = try? JSONEncoder().encode(s) { defaults.set(data, forKey: key(length)) }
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

    func newGame(_ length: Int) {
        start(WordGuessEngine(length: length, seed: .random(in: .min ... .max), words: words))
        persist()
    }

    func resumeSave() {
        guard let save = pendingSave else { return }
        start(save)
    }

    private func start(_ e: WordGuessEngine) {
        pendingSave = nil
        message = nil
        finalStats = e.isOver ? statsStore.stats(e.length) : nil
        engine = e
    }

    /// Back to the start screen, after a game.
    func showStart() {
        engine = nil
        message = nil
        loadSave()
    }

    func stats(_ length: Int) -> WordGuessStats { statsStore.stats(length) }

    // MARK: - Play

    func type(_ letter: Character) {
        guard var engine else { return }
        let typed = engine.current.count
        engine.type(letter)
        if engine.current.count > typed { Sound.tap.play() }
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
                finalStats = statsStore.record(wonIn: engine.isWon ? engine.guesses.count : nil, engine.length)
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
        Sound.bump.play()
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

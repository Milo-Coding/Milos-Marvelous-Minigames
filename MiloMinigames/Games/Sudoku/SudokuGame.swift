import Foundation
import Observation

extension SudokuEngine {
    /// True once the player has entered anything (values, notes, or mistakes).
    var hasProgress: Bool {
        !isFinished && (values != givens || mistakes > 0 || notes.contains { !$0.isEmpty })
    }
}

/// UI-side state for a Sudoku session: wraps the pure engine plus selection,
/// notes mode, pause, play time, and the save slot.
@MainActor
@Observable
final class SudokuGame {
    static let gameID = "sudoku"

    struct Save: Codable, Equatable {
        var engine: SudokuEngine
        var elapsed: TimeInterval
        var pausedByUser: Bool
    }

    private let store: SaveStore
    private let best: BestScores
    private let now: () -> Date

    private(set) var engine: SudokuEngine?
    private(set) var isGenerating = false
    /// A saved game found on disk, offered to resume before play starts.
    private(set) var pendingSave: Save?
    private(set) var isPaused = false
    private var pausedByUser = false
    private var accumulated: TimeInterval = 0
    private var runningSince: Date?

    var selectedCell: Int?
    var isNotesMode = false
    /// A row, column or box just filled in, to light up.
    private(set) var completed: (id: Int, cells: Set<Int>)?
    private(set) var isNewBest = false

    init(store: SaveStore = .shared, best: BestScores = .shared, now: @escaping () -> Date = { Date() }) {
        self.store = store
        self.best = best
        self.now = now
    }

    // MARK: - Lifecycle

    func loadSave() {
        guard engine == nil, !isGenerating else { return }
        pendingSave = store.load(Save.self, for: Self.gameID)
    }

    /// Starting a new game now would throw away real progress.
    var newGameNeedsConfirmation: Bool {
        engine?.hasProgress ?? pendingSave?.engine.hasProgress ?? false
    }

    func newGame(_ difficulty: SudokuDifficulty) async {
        isGenerating = true
        pendingSave = nil
        store.delete(Self.gameID)
        let seed = UInt64.random(in: .min ... .max)
        let engine = await Task.detached(priority: .userInitiated) {
            SudokuEngine.generate(difficulty: difficulty, seed: seed)
        }.value
        start(engine, elapsed: 0, paused: false)
        isGenerating = false
        persist()
    }

    func resumeSave() {
        guard let save = pendingSave else { return }
        pendingSave = nil
        start(save.engine, elapsed: save.elapsed, paused: save.pausedByUser)
    }

    /// Back to the start screen, after a game.
    func showStart() {
        engine = nil
        loadSave()
    }

    /// The fastest time on a difficulty, in seconds.
    func bestTime(_ d: SudokuDifficulty) -> Double? { best.fastest(for: Self.gameID, d.rawValue) }

    /// The same puzzle from the beginning, clock included.
    func restart() {
        guard let engine else { return }
        start(SudokuEngine(difficulty: engine.difficulty, givens: engine.givens, solution: engine.solution), elapsed: 0, paused: false)
        persist()
    }

    private func start(_ engine: SudokuEngine, elapsed: TimeInterval, paused: Bool) {
        self.engine = engine
        selectedCell = engine.values.firstIndex(of: 0)
        isNotesMode = false
        completed = nil
        isNewBest = false
        accumulated = elapsed
        isPaused = paused
        pausedByUser = paused
        runningSince = paused || engine.isFinished ? nil : now()
    }

    // MARK: - Time and pause

    func elapsed(at date: Date) -> TimeInterval {
        accumulated + (runningSince.map { max(0, date.timeIntervalSince($0)) } ?? 0)
    }

    var canPause: Bool { engine.map { !$0.isFinished } ?? false }

    func pause() { pause(byUser: true) }

    func resume() {
        guard isPaused, canPause else { return }
        isPaused = false
        pausedByUser = false
        runningSince = now()
        persist()
    }

    /// App went to the background (or the screen is leaving): freeze the clock
    /// and save. Remembers whether the player had already paused themselves.
    func appDidLeave() {
        pause(byUser: pausedByUser)
        persist()
    }

    private func pause(byUser: Bool) {
        guard canPause else { return }
        stopClock()
        if !isPaused || byUser { pausedByUser = byUser }
        isPaused = true
        persist()
    }

    private func stopClock() {
        accumulated = elapsed(at: now())
        runningSince = nil
    }

    // MARK: - Moves

    func enter(_ digit: Int) {
        guard !isPaused, let engine, let cell = selectedCell, !engine.isGiven(cell) else { return }
        let move: SudokuEngine.Move
        if isNotesMode {
            move = .toggleNote(cell: cell, digit: digit)
        } else if engine.values[cell] == digit {
            move = .clear(cell: cell)
        } else {
            move = .place(cell: cell, digit: digit)
        }
        apply(move)
    }

    func erase() {
        guard !isPaused, let cell = selectedCell else { return }
        apply(.clear(cell: cell))
    }

    func undo() {
        guard !isPaused, engine?.canUndo == true else { return }
        engine?.undo()
        Sound.whoosh.play()
        persist()
    }

    private func apply(_ move: SudokuEngine.Move) {
        guard var engine else { return }
        do {
            let mistakes = engine.mistakes
            try engine.apply(move)
            self.engine = engine
            var sound = Sound.tap
            if engine.mistakes > mistakes {
                sound = .bump
            } else if case let .place(cell, _) = move {
                let groups = engine.completedGroups(through: cell)
                if !groups.isEmpty {
                    completed = ((completed?.id ?? 0) + 1, Set(groups.joined()))
                    sound = .pop(groups.count + 2)
                }
            }
            sound.play()
            if engine.isFinished {
                stopClock()
                isNewBest = best.recordTime(accumulated.rounded(.down), for: Self.gameID, engine.difficulty.rawValue)
            }
            persist()
        } catch {
            // Illegal move (given cell, notes on filled cell): ignore.
        }
    }

    // MARK: - Saving

    /// Writes the current game, or clears the slot once it's finished.
    func persist() {
        guard let engine else { return }
        if engine.isFinished {
            store.delete(Self.gameID)
        } else {
            store.save(Save(engine: engine, elapsed: elapsed(at: now()), pausedByUser: pausedByUser), for: Self.gameID)
        }
    }
}

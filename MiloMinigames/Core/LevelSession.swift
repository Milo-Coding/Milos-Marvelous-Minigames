import Foundation
import Observation

/// The rules of one numbered level.
protocol LevelEngine: Codable, Sendable {
    /// Deals the level. The same number always deals the same board.
    init(level: Int)
    var level: Int { get }
    var isWon: Bool { get }
    var isLost: Bool { get }
    var hasStarted: Bool { get }
    /// What the level has earned: 1 to 3 once won.
    var stars: Int { get }
    /// The same board, untouched.
    func restarted() -> Self
    /// Whether the rules can end a level in a loss. Where they can't, starting
    /// over counts as the failed try.
    static var canLose: Bool { get }
}

extension LevelEngine {
    var isFinished: Bool { isWon || isLost }
    func restarted() -> Self { Self(level: level) }
    static var canLose: Bool { true }
}

/// Playing one level game: the level in play, its Save, Pause, and the
/// progress along the path.
@MainActor
@Observable
final class LevelSession<Engine: LevelEngine> {
    let gameID: String
    private let store: SaveStore
    private let levels: LevelStore

    private(set) var engine: Engine?
    /// The level saved partway, offered on the path.
    private(set) var saved: Engine?
    private(set) var progress: LevelProgress
    private(set) var isDealing = false
    private(set) var isPaused = false
    /// Changes with every board dealt or dealt again, so that nothing
    /// animates from the old one.
    private(set) var boardID = 0
    /// Clears what a game keeps beside its engine, before a board is shown.
    @ObservationIgnored var onNewBoard: () -> Void = {}

    init(gameID: String, store: SaveStore = .shared, levels: LevelStore = .shared) {
        self.gameID = gameID
        self.store = store
        self.levels = levels
        progress = levels.progress(for: gameID)
    }

    /// Finds the Save, unless a level is already on screen.
    func load() {
        guard engine == nil else { return }
        saved = store.load(Engine.self, for: gameID)
    }

    /// Deals a level away from the main thread, as some take a while.
    func play(_ level: Int) {
        engine = nil
        saved = nil
        isDealing = true
        Task {
            let dealt = await Task.detached(priority: .userInitiated) { Engine(level: level) }.value
            guard isDealing else { return }
            show(dealt)
            persist()
        }
    }

    func resumeSave() {
        if let saved { show(saved) }
    }

    /// Shows a board straight away.
    func show(_ e: Engine) {
        isDealing = false
        saved = nil
        isPaused = false
        onNewBoard()
        boardID += 1
        engine = e
    }

    func restart() {
        guard let engine else { return }
        if !Engine.canLose, engine.hasStarted, !engine.isFinished { progress = levels.update(gameID) { $0.lose(engine.level) } }
        show(engine.restarted())
        persist()
    }

    /// Back to the path, keeping an unfinished level to resume.
    func showPath() {
        persist()
        isDealing = false
        isPaused = false
        onNewBoard()
        engine = nil
        load()
    }

    /// Whether the level in play, or else the newest, may be skipped.
    var canSkip: Bool { progress.canSkip && (engine == nil || engine?.level == progress.newest) }

    /// Skips the newest level, and goes on to the next if one is in play.
    func skip() {
        guard canSkip else { return }
        if let level = (engine ?? saved)?.level, level == progress.newest { store.delete(gameID); saved = nil }
        progress = levels.update(gameID) { $0.skip() }
        if engine != nil { play(progress.newest) }
    }

    // MARK: - Pause

    var canPause: Bool { engine.map { !$0.isFinished } ?? false }

    func pause() {
        guard canPause else { return }
        isPaused = true
        persist()
    }

    func resume() { isPaused = false }

    // MARK: - Play

    /// Makes a move, and records the result if it ends the level. Does nothing
    /// while paused or once finished.
    @discardableResult
    func change<T>(saving: Bool = true, _ move: (inout Engine) -> T) -> T? {
        guard !isPaused, var e = engine, !e.isFinished else { return nil }
        let result = move(&e)
        engine = e
        if e.isWon { progress = levels.update(gameID) { $0.win(e.level, stars: e.stars) } }
        if e.isLost { progress = levels.update(gameID) { $0.lose(e.level) } }
        if saving || e.isFinished { persist() }
        return result
    }

    /// Writes the current level, or clears the slot once it's finished.
    func persist() {
        guard let engine else { return }
        if engine.isFinished { store.delete(gameID) } else { store.save(engine, for: gameID) }
    }
}

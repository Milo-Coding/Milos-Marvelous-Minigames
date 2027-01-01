import Foundation
import Observation

/// The rules of one run that is played for score until it ends.
protocol RunEngine: Codable, Sendable {
    var score: Int { get }
    var isFinished: Bool { get }
    var hasStarted: Bool { get }
    /// The Best this run counts toward, where a game keeps more than one.
    var bestKey: String { get }
    /// A race is won by finishing it, and its Best is the fastest time.
    static var isRace: Bool { get }
    /// How long a race has taken.
    var seconds: Double { get }
    /// A new run with the same choices.
    func restarted() -> Self
}

extension RunEngine {
    var bestKey: String { BestScores.run }
    static var isRace: Bool { false }
    var seconds: Double { 0 }
}

/// Playing one run game: the run in play, its Save, Pause, the Best, and the
/// clock of games that move by themselves.
@MainActor
@Observable
final class RunSession<Engine: RunEngine> {
    let gameID: String
    private let store: SaveStore
    private let best: BestScores

    private(set) var engine: Engine?
    /// The run saved partway, offered on the start screen.
    private(set) var saved: Engine?
    private(set) var isPaused = false { didSet { updateClock() } }
    /// The game is on screen and the app is active.
    var isOnScreen = false { didSet { updateClock() } }
    private(set) var isNewBest = false
    /// The Best before this run.
    private(set) var previousBest = 0
    /// Changes with every new run, so that nothing animates from the old one.
    private(set) var runID = 0
    /// Clears what a game keeps beside its engine, before a run is shown.
    @ObservationIgnored var onNewRun: () -> Void = {}
    /// Called once for every run, when it's over or left for a new one.
    @ObservationIgnored var onRunEnd: (Engine) -> Void = { _ in }
    /// Called many times a second while a run is on, with the seconds passed.
    @ObservationIgnored var onTick: ((Double) -> Void)?
    @ObservationIgnored private var clock: Task<Void, Never>?

    init(gameID: String, store: SaveStore = .shared, best: BestScores = .shared) {
        self.gameID = gameID
        self.store = store
        self.best = best
    }

    func best(_ key: String = BestScores.run) -> Int { best.best(for: gameID, key) }
    /// The fastest finish of a race.
    private(set) var fastest: Double?
    var shownBest: Int { max(previousBest, engine?.score ?? 0) }

    /// Finds the Save, unless a run is already on screen.
    func load() {
        guard engine == nil else { return }
        saved = store.load(Engine.self, for: gameID)
        fastest = best.fastest(for: gameID)
    }

    func play(_ e: Engine) {
        if let left = engine ?? saved, !left.isFinished { onRunEnd(left) }
        show(e)
        persist()
    }

    func resumeSave() {
        if let saved { show(saved) }
    }

    private func show(_ e: Engine) {
        saved = nil
        onNewRun()
        isNewBest = false
        previousBest = best(e.bestKey)
        runID += 1
        engine = e
        isPaused = false
    }

    func restart() {
        if let engine { play(engine.restarted()) }
    }

    /// Back to the start screen, keeping an unfinished run to resume.
    func showStart() {
        persist()
        onNewRun()
        engine = nil
        isPaused = false
        load()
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

    /// Makes a move, and records the score if it ends the run. Does nothing
    /// while paused or once finished.
    @discardableResult
    func change<T>(saving: Bool = true, _ move: (inout Engine) -> T) -> T? {
        guard !isPaused, var e = engine, !e.isFinished else { return nil }
        let result = move(&e)
        engine = e
        if e.isFinished {
            isNewBest = Engine.isRace ? best.recordTime(e.seconds, for: gameID) : best.record(e.score, for: gameID, e.bestKey) || e.score > previousBest
            fastest = best.fastest(for: gameID)
            onRunEnd(e)
        }
        if saving || e.isFinished { persist() }
        return result
    }

    /// Keeps the score so far, for a run that can be left for good partway.
    func bankScore() {
        if let engine { best.record(engine.score, for: gameID, engine.bestKey) }
    }

    /// Writes the current run, or clears the slot once it's over.
    func persist() {
        guard let engine else { return }
        if engine.isFinished { store.delete(gameID) } else { store.save(engine, for: gameID) }
    }

    // MARK: - Clock

    private var isClockRunning: Bool { onTick != nil && isOnScreen && !isPaused && canPause }

    private func updateClock() {
        guard isClockRunning, clock == nil else { return }
        clock = Task {
            let began = ContinuousClock.now
            var last = began
            while isClockRunning, !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(16))
                let now = ContinuousClock.now
                let step = (now - last) / .seconds(1)
                last = now
                guard isClockRunning else { break }
                // A long stall, such as coming back to the app, mustn't skip ahead.
                // Time starts slowly, so the player can find their place first.
                onTick?(min(step, 0.1) * min(1, 0.15 + (now - began) / .seconds(1)))
            }
            clock = nil
        }
    }
}

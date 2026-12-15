import SwiftUI
import Observation

/// UI-side state for Arena Draft: drafting, the battle clock and its 2×
/// speed, Pause, Best scores and the save.
@MainActor
@Observable
final class ArenaDraftGame {
    static let gameID = "arenaDraft"
    private static let fastKey = "arenaDraft.fast"

    private let store: SaveStore
    private let best: BestScores
    private(set) var engine: ArenaDraftEngine?
    private(set) var pendingSave: ArenaDraftEngine?
    var isOnScreen = false {
        didSet { updateClock() }
    }
    private(set) var isPaused = false {
        didSet { updateClock() }
    }
    /// Battles play at double speed. Kept between battles and games.
    var isFast = UserDefaults.standard.bool(forKey: fastKey) {
        didSet { UserDefaults.standard.set(isFast, forKey: Self.fastKey) }
    }
    private(set) var isNewBest = false
    private(set) var previousBest = 0
    /// Particles, hit flashes and shake for the arena.
    @ObservationIgnored let fx = GameFX()
    @ObservationIgnored private var clockTask: Task<Void, Never>?

    init(store: SaveStore = .shared, best: BestScores = .shared) {
        self.store = store
        self.best = best
    }

    private var isClockRunning: Bool { isOnScreen && !isPaused && engine?.phase == .battle }

    func loadSave() {
        guard engine == nil else { return }
        pendingSave = store.load(ArenaDraftEngine.self, for: Self.gameID)
    }

    var newGameNeedsConfirmation: Bool {
        (engine ?? pendingSave).map { $0.hasStarted && !$0.isFinished } ?? false
    }

    func newGame(_ difficulty: PuzzleDifficulty) {
        start(ArenaDraftEngine(difficulty: difficulty, seed: .random(in: .min ... .max)))
        persist()
    }

    func resumeSave() {
        guard let save = pendingSave else { return }
        start(save)
    }

    private func start(_ e: ArenaDraftEngine) {
        pendingSave = nil
        isNewBest = false
        previousBest = best.best(for: Self.gameID, e.difficulty)
        engine = e
        isPaused = false
        updateClock()
    }

    func abandon() {
        engine = nil
        pendingSave = nil
        isPaused = false
        store.delete(Self.gameID)
    }

    func pause() {
        guard let engine, engine.phase == .battle else {
            persist()
            return
        }
        isPaused = true
        persist()
    }

    func resume() { isPaused = false }

    var shownBest: Int { max(previousBest, engine?.score ?? 0) }

    func pick(_ index: Int) {
        guard var engine else { return }
        try? engine.pick(index)
        self.engine = engine
        persist()
        updateClock()
    }

    func proceed() {
        guard var engine else { return }
        engine.proceed()
        self.engine = engine
        persist()
    }

    // MARK: - Clock

    private func step(_ seconds: Double) {
        guard var engine, engine.phase == .battle, !isPaused else { return }
        engine.tick(seconds * (isFast ? 2 : 1))
        self.engine = engine
        if engine.phase != .battle {
            if engine.isOver {
                isNewBest = best.record(engine.score, for: Self.gameID, engine.difficulty)
            }
            persist()
        }
    }

    private func updateClock() {
        if isClockRunning { startClock() }
    }

    private func startClock() {
        guard clockTask == nil else { return }
        clockTask = Task {
            var last = ContinuousClock.now
            while isClockRunning, !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(16))
                let now = ContinuousClock.now
                let d = now - last
                last = now
                guard isClockRunning else { break }
                let seconds = Double(d.components.seconds) + Double(d.components.attoseconds) / 1e18
                step(min(seconds, 0.1))
            }
            clockTask = nil
        }
    }

    func persist() {
        guard let engine else { return }
        if engine.isFinished {
            store.delete(Self.gameID)
        } else {
            store.save(engine.savable, for: Self.gameID)
        }
    }
}

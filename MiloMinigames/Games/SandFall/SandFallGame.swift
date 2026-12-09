import SwiftUI
import Observation

/// UI-side state for Sand Fall: the clock that makes pieces fall and sand
/// slide, the touch gestures, Pause, clear flashes, Best scores and the save.
@MainActor
@Observable
final class SandFallGame {
    static let gameID = "sandFall"

    /// Bands that just cleared, flashing for a moment.
    struct Flash: Equatable {
        let id: Int
        let grains: [Int]
        let points: Int
        /// The highest chain among them (1 when there was no chain).
        let chain: Int
    }

    /// One drag on the Well. The first clear direction decides what it does:
    /// sideways moves the piece, down drops it faster.
    private struct Swipe {
        enum Axis { case undecided, sideways, down }
        var axis = Axis.undecided
        var cols = 0
        var rows = 0
    }

    private let store: SaveStore
    private let best: BestScores
    private(set) var engine: SandFallEngine?
    private(set) var pendingSave: SandFallEngine?
    /// The game is on screen and the app is active.
    var isOnScreen = false {
        didSet { updateClock() }
    }
    /// The player paused: pieces stop and the Well is hidden.
    private(set) var isPaused = false {
        didSet { updateClock() }
    }
    private(set) var flash: Flash?
    private(set) var isNewBest = false
    private(set) var previousBest = 0
    @ObservationIgnored private var swipe: Swipe?
    @ObservationIgnored private var clockTask: Task<Void, Never>?
    @ObservationIgnored private var flashTask: Task<Void, Never>?

    init(store: SaveStore = .shared, best: BestScores = .shared) {
        self.store = store
        self.best = best
    }

    /// After a rules change: clears old Bests, and removes a Save from the
    /// old rules (it no longer decodes) so the Library doesn't offer it.
    static func dropOutdatedResults(store: SaveStore = .shared, best: BestScores = .shared) {
        best.resetIfRulesChanged(for: gameID, rules: SandFallEngine.rules)
        if store.hasSave(for: gameID) { _ = store.load(SandFallEngine.self, for: gameID) }
    }

    private var isClockRunning: Bool { isOnScreen && !isPaused && engine.map { !$0.isOver } ?? false }

    func loadSave() {
        guard engine == nil else { return }
        pendingSave = store.load(SandFallEngine.self, for: Self.gameID)
    }

    var newGameNeedsConfirmation: Bool {
        (engine ?? pendingSave).map { $0.hasStarted && !$0.isFinished } ?? false
    }

    func newGame(_ difficulty: PuzzleDifficulty) {
        start(SandFallEngine(difficulty: difficulty, seed: .random(in: .min ... .max)))
        persist()
    }

    func resumeSave() {
        guard let save = pendingSave else { return }
        start(save)
    }

    private func start(_ e: SandFallEngine) {
        pendingSave = nil
        swipe = nil
        flash = nil
        isNewBest = false
        previousBest = best.best(for: Self.gameID, e.difficulty)
        engine = e
        isPaused = false
        updateClock()
    }

    func abandon() {
        engine = nil
        pendingSave = nil
        swipe = nil
        flash = nil
        isPaused = false
        store.delete(Self.gameID)
    }

    /// Pauses a game in progress (the pause button, or leaving the app).
    func pause() {
        guard let engine, !engine.isOver else { return }
        swipe = nil
        isPaused = true
        persist()
    }

    func resume() { isPaused = false }

    var shownBest: Int { max(previousBest, engine?.score ?? 0) }

    // MARK: - Play

    /// Applies a change to the game, then handles what it caused.
    private func play(_ change: (inout SandFallEngine) -> [SandFallEngine.Clear]) {
        guard var engine, !engine.isOver, !isPaused else { return }
        let lockedBefore = engine.locked, scoreBefore = engine.score
        let clears = change(&engine)
        self.engine = engine
        if !clears.isEmpty { showFlash(clears) }
        if engine.isOver {
            isNewBest = best.record(engine.score, for: Self.gameID, engine.difficulty)
        }
        if engine.locked != lockedBefore || engine.score != scoreBefore { persist() }
    }

    func rotate() { play { $0.rotate(); return [] } }
    func move(by cols: Int) { play { $0.move(by: cols); return [] } }
    func hardDrop() { play { $0.hardDrop() } }

    /// Follows a drag on the Well; `cell` is one block's width in points.
    func swipeChanged(_ t: CGSize, cell: CGFloat) {
        guard cell > 0 else { return }
        var s = swipe ?? Swipe()
        if s.axis == .undecided {
            if abs(t.width) > 12, abs(t.width) > abs(t.height) {
                s.axis = .sideways
            } else if t.height > 12, t.height > abs(t.width) {
                s.axis = .down
            }
        }
        switch s.axis {
        case .undecided: break
        case .sideways:
            let target = Int(t.width / (cell * 0.9))
            play { e in
                while s.cols < target { e.move(by: 1); s.cols += 1 }
                while s.cols > target { e.move(by: -1); s.cols -= 1 }
                return []
            }
        case .down:
            let target = Int(t.height / cell)
            play { e in
                while s.rows < target { e.softDrop(); s.rows += 1 }
                return []
            }
        }
        swipe = s
    }

    /// Ends a drag: a tap turns the piece, a fast flick down drops it.
    func swipeEnded(_ t: CGSize, velocity: CGSize) {
        let s = swipe ?? Swipe()
        swipe = nil
        switch s.axis {
        case .undecided:
            if hypot(t.width, t.height) < 12 { rotate() }
        case .down:
            if velocity.height > 900 { hardDrop() }
        case .sideways: break
        }
    }

    private func showFlash(_ clears: [SandFallEngine.Clear]) {
        flashTask?.cancel()
        flash = Flash(id: (flash?.id ?? 0) + 1,
                      grains: clears.flatMap(\.grains),
                      points: clears.map(\.points).reduce(0, +),
                      chain: clears.map(\.chain).max() ?? 1)
        flashTask = Task {
            try? await Task.sleep(for: .milliseconds(900))
            guard !Task.isCancelled else { return }
            flash = nil
        }
    }

    // MARK: - Clock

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
                let step = now - last
                last = now
                guard isClockRunning else { break }
                let seconds = Double(step.components.seconds) + Double(step.components.attoseconds) / 1e18
                // A long stall (e.g. coming back from the background) shouldn't drop the piece.
                play { $0.tick(min(seconds, 0.1)) }
            }
            clockTask = nil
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

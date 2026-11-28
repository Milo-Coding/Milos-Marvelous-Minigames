import SwiftUI
import Observation

/// UI-side state for Stack Fall: the clock that makes pieces fall, the touch
/// gestures, Pause, clear flashes, Best scores and the save slot.
@MainActor
@Observable
final class StackFallGame {
    static let gameID = "stackFall"

    /// Rows that just cleared, flashing for a moment.
    struct Flash: Equatable {
        let id: Int
        let rows: [Int]
        let points: Int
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
    private(set) var engine: StackFallEngine?
    private(set) var pendingSave: StackFallEngine?
    /// The game is on screen and the app is active.
    var isOnScreen = false {
        didSet { updateClock() }
    }
    /// The player paused: pieces stop and the Well is hidden.
    private(set) var isPaused = false {
        didSet { updateClock() }
    }
    private(set) var flash: Flash?
    /// Ticks for the rumble after a four-row clear.
    private(set) var rumble = 0
    private(set) var isNewBest = false
    private(set) var previousBest = 0
    @ObservationIgnored private var swipe: Swipe?
    @ObservationIgnored private var clockTask: Task<Void, Never>?
    @ObservationIgnored private var flashTask: Task<Void, Never>?

    init(store: SaveStore = .shared, best: BestScores = .shared) {
        self.store = store
        self.best = best
    }

    private var isClockRunning: Bool { isOnScreen && !isPaused && engine.map { !$0.isOver } ?? false }

    func loadSave() {
        guard engine == nil else { return }
        pendingSave = store.load(StackFallEngine.self, for: Self.gameID)
    }

    var newGameNeedsConfirmation: Bool {
        (engine ?? pendingSave).map { $0.hasStarted && !$0.isFinished } ?? false
    }

    func newGame(_ difficulty: PuzzleDifficulty) {
        start(StackFallEngine(difficulty: difficulty, seed: .random(in: .min ... .max)))
        persist()
    }

    func resumeSave() {
        guard let save = pendingSave else { return }
        start(save)
    }

    private func start(_ e: StackFallEngine) {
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

    /// Applies a change to the game, then handles any lock it caused.
    private func play(_ change: (inout StackFallEngine) -> StackFallEngine.Clear?) {
        guard var engine, !engine.isOver, !isPaused else { return }
        let lockedBefore = engine.locked
        let clear = change(&engine)
        self.engine = engine
        if let clear, !clear.rows.isEmpty { showFlash(clear) }
        if engine.isOver {
            isNewBest = best.record(engine.score, for: Self.gameID, engine.difficulty)
        }
        if engine.locked != lockedBefore { persist() }
    }

    func rotate() { play { $0.rotate(); return nil } }
    func move(by cols: Int) { play { $0.move(by: cols); return nil } }
    func hardDrop() { play { $0.hardDrop() } }
    func hold() { play { $0.holdPiece(); return nil } }

    /// Follows a drag on the Well; `cell` is one cell's width in points.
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
                return nil
            }
        case .down:
            let target = Int(t.height / cell)
            play { e in
                while s.rows < target { e.softDrop(); s.rows += 1 }
                return nil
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

    private func showFlash(_ clear: StackFallEngine.Clear) {
        flashTask?.cancel()
        flash = Flash(id: (flash?.id ?? 0) + 1, rows: clear.rows, points: clear.points)
        let big = clear.rows.count == 4
        flashTask = Task {
            if big {
                for _ in 0..<4 {
                    rumble += 1
                    try? await Task.sleep(for: .milliseconds(70))
                }
            }
            try? await Task.sleep(for: .milliseconds(big ? 620 : 900))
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

import SwiftUI
import Observation

/// UI-side state for Rush Rescue: the clock that lets Passengers board, the
/// Passengers on their way to a Bay, the latest Bump or wiggle (for a
/// shake), Pause, and the save slot.
@MainActor
@Observable
final class RushRescueGame {
    static let gameID = "rushRescue"
    /// How often the front Passenger may board.
    static let boardInterval: Duration = .milliseconds(170)
    /// A Passenger's walk from the line to its Bay.
    static let walkTime = 0.3

    struct Bump: Equatable {
        /// Changes with every Bump so repeats still animate.
        let count: Int
        let vehicle: Int
        let blocker: Int
    }

    /// A free Vehicle that had no Bay to go to.
    struct Wiggle: Equatable {
        let count: Int
        let vehicle: Int
    }

    /// A Passenger on screen, walking from the front of the line to a Bay.
    struct Rider: Identifiable, Equatable {
        let id: Int
        let color: Int
        let bay: Int
        let born: ContinuousClock.Instant
    }

    private let store: SaveStore
    private(set) var engine: RushRescueEngine?
    private(set) var pendingSave: RushRescueEngine?
    private(set) var isDealing = false
    private(set) var lastBump: Bump?
    private(set) var lastWiggle: Wiggle?
    private(set) var riders: [Rider] = []
    /// The player paused: the board is hidden and nobody boards.
    private(set) var isPaused = false
    private var shakes = 0
    private var riderCount = 0
    /// The game is on screen and the app is active.
    var isOnScreen = false {
        didSet { if isOnScreen { startClock() } }
    }
    private var clockTask: Task<Void, Never>?

    init(store: SaveStore = .shared) {
        self.store = store
    }

    func loadSave() {
        guard engine == nil else { return }
        pendingSave = store.load(RushRescueEngine.self, for: Self.gameID)
    }

    var newGameNeedsConfirmation: Bool {
        (engine ?? pendingSave).map { $0.hasStarted && !$0.isFinished } ?? false
    }

    func newGame(_ difficulty: PuzzleDifficulty) {
        clear()
        engine = nil
        isDealing = true
        let seed = UInt64.random(in: .min ... .max)
        Task {
            let dealt = await Task.detached(priority: .userInitiated) {
                RushRescueEngine(difficulty: difficulty, seed: seed)
            }.value
            guard isDealing else { return }
            isDealing = false
            engine = dealt
            persist()
        }
    }

    func resumeSave() {
        guard let save = pendingSave else { return }
        clear()
        engine = save
    }

    func abandon() {
        isDealing = false
        engine = nil
        clear()
        store.delete(Self.gameID)
    }

    private func clear() {
        pendingSave = nil
        lastBump = nil
        lastWiggle = nil
        riders = []
        isPaused = false
    }

    // MARK: - Pause

    var canPause: Bool { engine.map { !$0.isFinished } ?? false }

    func pause() {
        guard canPause else { return }
        isPaused = true
        persist()
    }

    func resume() { isPaused = false }

    /// Replays the board this game was dealt, with full Hearts.
    func restart() {
        guard var engine else { return }
        engine.restart()
        clear()
        self.engine = engine
        persist()
    }

    // MARK: - Play

    func tap(_ id: Int) {
        guard !isPaused, var engine else { return }
        let result = engine.tap(id)
        self.engine = engine
        switch result {
        case let .bumped(into: b):
            shakes += 1
            lastBump = Bump(count: shakes, vehicle: id, blocker: b)
        case .noBay:
            shakes += 1
            lastWiggle = Wiggle(count: shakes, vehicle: id)
        case .escaped, .ignored:
            break
        }
        persist()
    }

    /// Lets the front Passenger board, and retires Riders who have arrived.
    func step(now: ContinuousClock.Instant = .now) {
        riders.removeAll { now - $0.born > .seconds(Self.walkTime) }
        guard !isPaused, var engine, let boarding = engine.board() else { return }
        self.engine = engine
        riderCount += 1
        riders.append(Rider(id: riderCount, color: boarding.color, bay: boarding.bay, born: now))
        if !engine.canBoard { persist() }
    }

    private func startClock() {
        guard clockTask == nil else { return }
        clockTask = Task {
            while isOnScreen, !Task.isCancelled {
                try? await Task.sleep(for: Self.boardInterval)
                withAnimation(.spring(duration: 0.4, bounce: 0.25)) { step() }
            }
            clockTask = nil
        }
    }

    func persist() {
        guard let engine else { return }
        if engine.isFinished {
            store.delete(Self.gameID)
        } else {
            store.save(engine, for: Self.gameID)
        }
    }
}

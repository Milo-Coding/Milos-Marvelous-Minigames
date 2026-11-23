import SwiftUI
import Observation

/// UI-side state for Grill Sort: the picked-up item, the countdown, and the
/// save slot.
@MainActor
@Observable
final class GrillSortGame {
    typealias Spot = GrillSortEngine.Spot
    static let gameID = "grillSort"

    private let store: SaveStore
    private(set) var engine: GrillSortEngine?
    private(set) var pendingSave: GrillSortEngine?
    /// The item the player picked up.
    var selected: Spot?
    /// Counts down only while the game is on screen and the app is active.
    var isClockRunning = false {
        didSet { if isClockRunning { startClock() } }
    }
    private var clockTask: Task<Void, Never>?
    /// A new board is being dealt (checking it's solvable takes a moment).
    private(set) var isDealing = false

    init(store: SaveStore = .shared) {
        self.store = store
    }

    func loadSave() {
        guard engine == nil else { return }
        pendingSave = store.load(GrillSortEngine.self, for: Self.gameID)
    }

    var newGameNeedsConfirmation: Bool {
        (engine ?? pendingSave).map { $0.hasStarted && !$0.isFinished } ?? false
    }

    func newGame(_ difficulty: PuzzleDifficulty) {
        pendingSave = nil
        selected = nil
        engine = nil
        isDealing = true
        let seed = UInt64.random(in: .min ... .max)
        Task {
            let dealt = await Task.detached(priority: .userInitiated) {
                GrillSortEngine(difficulty: difficulty, seed: seed)
            }.value
            guard isDealing else { return }
            isDealing = false
            engine = dealt
            persist()
        }
    }

    func resumeSave() {
        guard let save = pendingSave else { return }
        pendingSave = nil
        selected = nil
        engine = save
    }

    func abandon() {
        isDealing = false
        engine = nil
        pendingSave = nil
        selected = nil
        store.delete(Self.gameID)
    }

    // MARK: - Play

    /// Tapping an item picks it up (or puts it back); tapping another Grill
    /// with room moves the picked-up item there.
    func tap(_ spot: Spot) {
        guard let engine, !engine.isFinished else { return }
        if let s = selected {
            if s == spot { selected = nil; return }
            if engine.canMove(from: s, toGrill: spot.grill) {
                move(s, to: spot.grill, index: spot.index)
                return
            }
        }
        selected = engine.item(at: spot) != nil && !engine.grills[spot.grill].isLocked ? spot : nil
    }

    func tapGrill(_ grill: Int) {
        guard let s = selected, let engine, engine.canMove(from: s, toGrill: grill) else { return }
        move(s, to: grill, index: nil)
    }

    private func move(_ from: Spot, to grill: Int, index: Int?) {
        guard var engine else { return }
        try? engine.move(from: from, toGrill: grill, index: index)
        self.engine = engine
        selected = nil
        persist()
    }

    func undo() {
        guard var engine else { return }
        engine.undo()
        self.engine = engine
        selected = nil
        persist()
    }

    func shuffle() {
        guard var engine else { return }
        engine.shuffle()
        self.engine = engine
        selected = nil
        persist()
    }

    private func startClock() {
        guard clockTask == nil else { return }
        clockTask = Task {
            var last = ContinuousClock.now
            var sinceSave: Duration = .zero
            while isClockRunning, !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(250))
                let now = ContinuousClock.now
                let step = now - last
                last = now
                guard isClockRunning, var engine, !engine.isFinished else { continue }
                engine.tick(Double(step.components.seconds) + Double(step.components.attoseconds) / 1e18)
                self.engine = engine
                sinceSave += step
                if sinceSave > .seconds(5) || engine.isFinished {
                    sinceSave = .zero
                    persist()
                }
            }
            clockTask = nil
        }
    }

    /// Writes the current game, or clears the slot once it's finished.
    func persist() {
        guard let engine else { return }
        if engine.isFinished {
            store.delete(Self.gameID)
        } else {
            store.save(engine, for: Self.gameID)
        }
    }
}

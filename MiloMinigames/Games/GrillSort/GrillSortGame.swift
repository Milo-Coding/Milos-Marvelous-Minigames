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
    /// The game is on screen and the app is active.
    var isOnScreen = false {
        didSet { updateClock() }
    }
    /// The player paused: the clock stops and the board is hidden.
    var isPaused = false {
        didSet { updateClock() }
    }
    /// Counts down only while on screen and not paused.
    private var isClockRunning: Bool { isOnScreen && !isPaused }
    /// An item being dragged: where it came from and where the finger is.
    struct Drag: Equatable {
        let spot: Spot
        let start: CGPoint
        var location: CGPoint
    }
    var drag: Drag?
    /// Each Grill's frame on the board, for working out where a drag ends.
    @ObservationIgnored var grillFrames: [Int: CGRect] = [:]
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
        drag = nil
        isPaused = false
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
        isPaused = false
        engine = save
    }

    /// Pauses a game in progress (the pause button, or leaving the app).
    func pause() {
        guard let engine, !engine.isFinished else { return }
        selected = nil
        drag = nil
        isPaused = true
    }

    func resume() { isPaused = false }

    /// The same board again, from the start.
    func restart() {
        guard var engine, engine.canRestart else { return }
        engine.restart()
        self.engine = engine
        selected = nil
        drag = nil
        isPaused = false
        persist()
    }

    func abandon() {
        isDealing = false
        engine = nil
        pendingSave = nil
        selected = nil
        drag = nil
        isPaused = false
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

    /// Whether a drag from `spot` may start.
    func canDrag(_ spot: Spot) -> Bool {
        guard let engine, !engine.isFinished, !isPaused else { return false }
        return engine.item(at: spot) != nil && !engine.grills[spot.grill].isLocked
    }

    /// Drops a dragged item on Grill `grill`, near Spot `index`: that Spot if
    /// it's free, otherwise the nearest free one. Returns false if the drop
    /// isn't allowed (the item springs back).
    @discardableResult
    func drop(_ from: Spot, onGrill grill: Int, near index: Int) -> Bool {
        guard let engine, engine.canMove(from: from, toGrill: grill) else { return false }
        let spots = engine.grills[grill].spots
        let free = spots.indices.filter { spots[$0] == nil }
        let target = free.min { abs($0 - index) < abs($1 - index) }
        move(from, to: grill, index: target)
        return true
    }

    func dragChanged(_ spot: Spot, start: CGPoint, location: CGPoint) {
        if drag == nil {
            guard canDrag(spot) else { return }
            selected = nil
            drag = Drag(spot: spot, start: start, location: location)
        } else {
            drag?.location = location
        }
    }

    /// Ends a drag at `location`. Returns false if the item has to spring back.
    func dragEnded(at location: CGPoint) -> Bool {
        guard let d = drag else { return true }
        guard let (grill, frame) = grillFrames.first(where: { $0.value.contains(location) }) else { return false }
        let third = (location.x - frame.minX) / max(frame.width, 1) * CGFloat(GrillSortEngine.spotsPerGrill)
        let index = min(GrillSortEngine.spotsPerGrill - 1, max(0, Int(third)))
        guard drop(d.spot, onGrill: grill, near: index) else { return false }
        drag = nil
        return true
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

    private func updateClock() {
        if isClockRunning { startClock() }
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

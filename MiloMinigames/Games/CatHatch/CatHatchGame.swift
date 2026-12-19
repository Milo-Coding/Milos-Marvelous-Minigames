import SwiftUI
import Observation

/// UI-side state for Cat Hatch: the countdown, the Block being dragged,
/// Pause, and the save slot.
@MainActor
@Observable
final class CatHatchGame {
    typealias Engine = CatHatchEngine
    static let gameID = "catHatch"

    private let store: SaveStore
    private(set) var engine: Engine?
    private(set) var pendingSave: Engine?
    private(set) var isDealing = false
    /// The player paused: the clock stops and the board is hidden.
    private(set) var isPaused = false {
        didSet { updateClock() }
    }
    /// The game is on screen and the app is active.
    var isOnScreen = false {
        didSet { updateClock() }
    }
    /// The Block under the finger, and how many cells it has moved this drag.
    private(set) var dragging: Int?
    private var dragMoved = (rows: 0, cols: 0)
    private var dragBefore: Engine.Board?
    /// Goes up each time a Cat drops in, for haptics.
    private(set) var drops = 0
    /// Goes up each time a Block fills and goes, for haptics.
    private(set) var emptied = 0
    private var clockTask: Task<Void, Never>?

    init(store: SaveStore = .shared) {
        self.store = store
    }

    func loadSave() {
        guard engine == nil else { return }
        pendingSave = store.load(Engine.self, for: Self.gameID)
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
                Engine(difficulty: difficulty, seed: seed)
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
        isPaused = false
        dragging = nil
        dragBefore = nil
    }

    // MARK: - Pause

    var canPause: Bool { engine.map { !$0.isFinished } ?? false }

    func pause() {
        guard canPause else { return }
        endDrag()
        isPaused = true
        persist()
    }

    func resume() { isPaused = false }

    func restart() {
        guard var engine else { return }
        engine.restart()
        self.engine = engine
        clear()
        persist()
    }

    // MARK: - Play

    /// Moves Block `id` cell by cell toward where the finger has dragged it
    /// (`rows`, `cols` cells from where the drag began), as far as it can go.
    func drag(_ id: Int, toRows rows: Int, cols: Int) {
        guard !isPaused, var engine, !engine.isFinished, engine.block(id) != nil else { return }
        if dragging != id {
            endDrag()
            dragging = id
            dragMoved = (0, 0)
            dragBefore = engine.board
        }
        var changed = false
        while dragMoved.rows != rows || dragMoved.cols != cols, engine.block(id) != nil {
            let dr = rows - dragMoved.rows, dc = cols - dragMoved.cols
            let vertical: Engine.Direction? = dr == 0 ? nil : dr > 0 ? .down : .up
            let horizontal: Engine.Direction? = dc == 0 ? nil : dc > 0 ? .right : .left
            // Try the axis that's further off first, then the other.
            let tries = abs(dr) >= abs(dc) ? [vertical, horizontal] : [horizontal, vertical]
            guard let d = tries.compactMap({ $0 }).first(where: { engine.canSlide(id, $0) }) else { break }
            if case let .moved(dropped, gone) = engine.slide(id, d) {
                drops += dropped.count
                if gone { emptied += 1 }
            }
            dragMoved.rows += d.dRow
            dragMoved.cols += d.dCol
            changed = true
        }
        guard changed else { return }
        self.engine = engine
        if engine.block(id) == nil || engine.isFinished { endDrag() }
    }

    func endDrag() {
        if let before = dragBefore, var engine {
            engine.markUndoPoint(before)
            self.engine = engine
            persist()
        }
        dragging = nil
        dragBefore = nil
    }

    func undo() {
        guard var engine else { return }
        endDrag()
        engine.undo()
        self.engine = engine
        persist()
    }

    // MARK: - Clock

    private var isClockRunning: Bool { isOnScreen && !isPaused }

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
                    if engine.isFinished { endDrag() }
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

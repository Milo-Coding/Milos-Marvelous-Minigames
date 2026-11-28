import SwiftUI
import Observation

/// UI-side state for Grid Blast: the dragged piece, where it would land, the
/// clear bursts, Best scores and the save slot.
@MainActor
@Observable
final class GridBlastGame {
    typealias Cell = GridBlastEngine.Cell
    static let gameID = "gridBlast"

    /// A Tray piece being dragged, and the finger's position in the play area.
    struct Drag: Equatable {
        let index: Int
        var location: CGPoint
    }

    /// Cells that just cleared, shown bursting for a moment.
    struct Burst: Equatable {
        let id: Int
        let cells: [Cell: Int]
        let points: Int
        let streak: Int
    }

    private let store: SaveStore
    private let best: BestScores
    private(set) var engine: GridBlastEngine?
    private(set) var pendingSave: GridBlastEngine?
    private(set) var drag: Drag?
    private(set) var burst: Burst?
    /// The finished game beat the old Best.
    private(set) var isNewBest = false
    /// The Best for the game on screen, before this game.
    private(set) var previousBest = 0
    /// The board's frame in the play area, for working out where a drag lands.
    var boardFrame: CGRect = .zero
    private var burstTask: Task<Void, Never>?

    init(store: SaveStore = .shared, best: BestScores = .shared) {
        self.store = store
        self.best = best
    }

    var cellSize: CGFloat { boardFrame.width / CGFloat(GridBlastEngine.size) }
    /// How far above the finger the bottom of a dragged piece floats.
    var lift: CGFloat { cellSize * 1.2 }

    func loadSave() {
        guard engine == nil else { return }
        pendingSave = store.load(GridBlastEngine.self, for: Self.gameID)
    }

    var newGameNeedsConfirmation: Bool {
        (engine ?? pendingSave).map { $0.hasStarted && !$0.isFinished } ?? false
    }

    func newGame(_ difficulty: PuzzleDifficulty) {
        start(GridBlastEngine(difficulty: difficulty, seed: .random(in: .min ... .max)))
        persist()
    }

    func resumeSave() {
        guard let save = pendingSave else { return }
        start(save)
    }

    private func start(_ e: GridBlastEngine) {
        pendingSave = nil
        drag = nil
        clearBurst()
        isNewBest = false
        previousBest = best.best(for: Self.gameID, e.difficulty)
        engine = e
    }

    func abandon() {
        engine = nil
        pendingSave = nil
        drag = nil
        clearBurst()
        store.delete(Self.gameID)
    }

    /// The Best to show: the stored one, or this game's score once it's higher.
    var shownBest: Int { max(previousBest, engine?.score ?? 0) }

    // MARK: - Dragging

    func dragChanged(_ index: Int, location: CGPoint) {
        guard let engine, !engine.isOver, engine.tray.indices.contains(index), engine.tray[index] != nil else { return }
        drag = Drag(index: index, location: location)
    }

    /// The dragged piece's top-left corner in the play area.
    func pieceOrigin(_ piece: GridBlastEngine.Piece, finger: CGPoint) -> CGPoint {
        CGPoint(x: finger.x - CGFloat(piece.width) * cellSize / 2,
                y: finger.y - lift - CGFloat(piece.height) * cellSize)
    }

    /// The grid cell the dragged piece would go at, if it fits there.
    var target: Cell? {
        guard let drag, let engine, cellSize > 0, let piece = engine.tray[drag.index] else { return nil }
        let o = pieceOrigin(piece, finger: drag.location)
        let cell = Cell(row: Int(((o.y - boardFrame.minY) / cellSize).rounded()),
                        col: Int(((o.x - boardFrame.minX) / cellSize).rounded()))
        return engine.fits(piece, at: cell) ? cell : nil
    }

    /// Drops the dragged piece where it would land, or sends it back to the Tray.
    func dragEnded() {
        defer { drag = nil }
        guard let drag, let cell = target else { return }
        place(drag.index, at: cell)
    }

    func place(_ index: Int, at cell: Cell) {
        guard var engine, let result = try? engine.place(index, at: cell) else { return }
        self.engine = engine
        if result.lines > 0 { showBurst(result, streak: engine.streak) }
        if engine.isOver { isNewBest = best.record(engine.score, for: Self.gameID, engine.difficulty) }
        persist()
    }

    private func showBurst(_ r: GridBlastEngine.Placement, streak: Int) {
        burstTask?.cancel()
        burst = Burst(id: (burst?.id ?? 0) + 1, cells: r.cleared, points: r.points, streak: streak)
        burstTask = Task {
            try? await Task.sleep(for: .milliseconds(900))
            guard !Task.isCancelled else { return }
            burst = nil
        }
    }

    private func clearBurst() {
        burstTask?.cancel()
        burstTask = nil
        burst = nil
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

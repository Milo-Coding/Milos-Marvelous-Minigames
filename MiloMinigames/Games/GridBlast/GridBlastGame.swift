import SwiftUI
import Observation

/// UI-side state for Grid Blast: the dragged piece, where it would land,
/// sounds and the clear bursts.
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
        let lines: Int
        let streak: Int
    }

    let session: RunSession<GridBlastEngine>
    var engine: GridBlastEngine? { session.engine }
    private(set) var drag: Drag?
    private(set) var burst: Burst?
    /// The board's frame in the play area, for working out where a drag lands.
    var boardFrame: CGRect = .zero
    @ObservationIgnored private var burstTask: Task<Void, Never>?

    init(store: SaveStore = .shared, best: BestScores = .shared) {
        session = RunSession(gameID: Self.gameID, store: store, best: best)
        session.onNewRun = { [weak self] in
            self?.drag = nil
            self?.burstTask?.cancel()
            self?.burst = nil
        }
    }

    var cellSize: CGFloat { boardFrame.width / CGFloat(GridBlastEngine.size) }
    /// How far above the finger the bottom of a dragged piece floats.
    var lift: CGFloat { cellSize * 1.2 }

    func dragChanged(_ index: Int, location: CGPoint) {
        guard let engine, !engine.isOver, engine.tray.indices.contains(index), engine.tray[index] != nil else { return }
        if drag == nil { Sound.tap.play() }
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
        guard let result = session.change({ try? $0.place(index, at: cell) }) ?? nil, let engine else { return }
        if result.lines > 0 {
            Sound.pop(engine.streak + result.lines - 1).play()
            showBurst(result, streak: engine.streak)
        } else {
            Sound.bump.play()
        }
    }

    private func showBurst(_ r: GridBlastEngine.Placement, streak: Int) {
        burstTask?.cancel()
        burst = Burst(id: (burst?.id ?? 0) + 1, cells: r.cleared, points: r.points, lines: r.lines, streak: streak)
        burstTask = Task {
            try? await Task.sleep(for: .milliseconds(900))
            guard !Task.isCancelled else { return }
            burst = nil
        }
    }
}

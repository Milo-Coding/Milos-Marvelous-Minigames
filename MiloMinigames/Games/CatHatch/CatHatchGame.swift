import SwiftUI
import Observation

/// UI-side state for Cat Hatch: the Block being dragged.
@MainActor
@Observable
final class CatHatchGame {
    typealias Engine = CatHatchEngine
    static let gameID = "catHatch"

    let session = LevelSession<CatHatchEngine>(gameID: gameID)
    private var engine: Engine? { session.engine }
    /// The Block under the finger, and how many cells it has moved this drag.
    private(set) var dragging: Int?
    private var dragMoved = (rows: 0, cols: 0)
    private var dragBefore: Engine.Board?
    /// Goes up each time a Cat drops in, for haptics.
    private(set) var drops = 0
    /// Goes up each time a Block fills and goes, for haptics.
    private(set) var emptied = 0

    init() {
        session.onNewBoard = { [weak self] in
            self?.dragging = nil
            self?.dragBefore = nil
        }
    }

    // MARK: - Play

    /// Moves Block `id` cell by cell toward where the finger has dragged it
    /// (`rows`, `cols` cells from where the drag began), as far as it can go.
    func drag(_ id: Int, toRows rows: Int, cols: Int) {
        guard !session.isPaused, let start = engine, !start.isFinished, start.block(id) != nil else { return }
        if dragging != id {
            endDrag()
            dragging = id
            dragMoved = (0, 0)
            dragBefore = start.board
        }
        var engine = start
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
        let cats = start.cats.count - engine.cats.count
        if engine.blocks.count < start.blocks.count { Sound.star.play() } else if cats > 0 { Sound.pop(cats).play() }
        session.change(saving: false) { $0 = engine }
        if engine.block(id) == nil { endDrag() }
    }

    func endDrag() {
        if let before = dragBefore { session.change { $0.markUndoPoint(before) } }
        dragging = nil
        dragBefore = nil
    }

    func undo() {
        endDrag()
        session.change { $0.undo() }
    }
}

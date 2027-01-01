import Foundation

/// A game where the player steers a piece falling into a Well.
protocol WellEngine {
    @discardableResult mutating func move(by cols: Int) -> Bool
    @discardableResult mutating func softDrop() -> Bool
}

/// One drag on a Well. The first clear direction decides what it does:
/// sideways moves the piece, down drops it faster.
struct WellSwipe {
    enum End { case turn, drop }
    private enum Axis { case undecided, sideways, down }
    private var axis = Axis.undecided
    private var cols = 0
    private var rows = 0

    /// Follows the drag; `cell` is one cell's width in points.
    mutating func changed<E: WellEngine>(_ t: CGSize, cell: CGFloat, in e: inout E) {
        guard cell > 0 else { return }
        if axis == .undecided {
            if abs(t.width) > 12, abs(t.width) > abs(t.height) {
                axis = .sideways
            } else if t.height > 12, t.height > abs(t.width) {
                axis = .down
            }
        }
        switch axis {
        case .undecided: break
        case .sideways:
            let target = Int(t.width / (cell * 0.9))
            while cols < target { e.move(by: 1); cols += 1 }
            while cols > target { e.move(by: -1); cols -= 1 }
        case .down:
            let target = Int(t.height / cell)
            while rows < target { e.softDrop(); rows += 1 }
        }
    }

    /// What lifting the finger does: a tap turns the piece, a fast flick down
    /// drops it.
    func ended(_ t: CGSize, velocity: CGSize) -> End? {
        switch axis {
        case .undecided: hypot(t.width, t.height) < 12 ? .turn : nil
        case .down: velocity.height > 900 ? .drop : nil
        case .sideways: nil
        }
    }
}

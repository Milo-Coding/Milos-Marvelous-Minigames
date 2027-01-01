import SwiftUI
import Observation

/// UI-side state for Grill Sort: the picked-up item, a drag, and the
/// countdown.
@MainActor
@Observable
final class GrillSortGame {
    typealias Spot = GrillSortEngine.Spot
    static let gameID = "grillSort"

    let session: LevelSession<GrillSortEngine>
    private var engine: GrillSortEngine? { session.engine }
    /// The item the player picked up.
    private(set) var selected: Spot?

    /// An item being dragged: where it came from and where the finger is.
    struct Drag: Equatable {
        let spot: Spot
        let start: CGPoint
        var location: CGPoint
    }
    var drag: Drag?
    /// Each Grill's frame on the board, for working out where a drag ends.
    @ObservationIgnored var grillFrames: [Int: CGRect] = [:]

    init(store: SaveStore = .shared, levels: LevelStore = .shared) {
        session = LevelSession(gameID: Self.gameID, store: store, levels: levels)
        session.onNewBoard = { [weak self] in self?.letGo() }
    }

    func letGo() {
        selected = nil
        drag = nil
    }

    // MARK: - Play

    /// Tapping an item picks it up (or puts it back); tapping another Grill
    /// with room moves the picked-up item there.
    func tap(_ spot: Spot) {
        guard let engine, !engine.isFinished, !session.isPaused else { return }
        if let s = selected {
            if s == spot { selected = nil; return }
            if engine.canMove(from: s, toGrill: spot.grill) {
                move(s, to: spot.grill, index: spot.index)
                return
            }
        }
        selected = canDrag(spot) ? spot : nil
        if selected != nil { Sound.tap.play() }
    }

    func tapGrill(_ grill: Int) {
        guard let s = selected, let engine, engine.canMove(from: s, toGrill: grill) else { return }
        move(s, to: grill, index: nil)
    }

    /// Whether a drag from `spot` may start.
    func canDrag(_ spot: Spot) -> Bool {
        guard let engine, !engine.isFinished, !session.isPaused else { return false }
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
        let cleared = engine?.cleared ?? 0
        session.change { try? $0.move(from: from, toGrill: grill, index: index) }
        selected = nil
        let now = engine?.cleared ?? 0
        if now > cleared { Sound.pop(now).play() } else { Sound.tap.play() }
    }

    func undo() {
        session.change { $0.undo() }
        letGo()
    }

    func shuffle() {
        session.change { $0.shuffle() }
        Sound.whoosh.play()
        letGo()
    }

    // MARK: - The clock

    /// Counts down for as long as the view's task runs; a paused session
    /// ignores the ticks.
    func runClock() async {
        var last = ContinuousClock.now
        var sinceSave = 0.0
        while !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(200))
            let now = ContinuousClock.now
            let step = (now - last) / .seconds(1)
            last = now
            sinceSave += step
            // A long gap means the app was asleep: that time is free.
            guard step < 2, !session.isPaused else { continue }
            session.change(saving: sinceSave > 5) { $0.tick(step) }
            if sinceSave > 5 { sinceSave = 0 }
            if engine?.isLost == true { letGo() }
        }
    }
}

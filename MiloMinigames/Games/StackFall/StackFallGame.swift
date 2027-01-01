import SwiftUI
import Observation

/// UI-side state for Stack Fall: the touch gestures, sounds and clear flashes.
@MainActor
@Observable
final class StackFallGame {
    static let gameID = "stackFall"

    /// Rows that just cleared, flashing for a moment.
    struct Flash: Equatable {
        let id: Int
        let rows: [Int]
        let points: Int
        var name: String? { [nil, nil, "Double!", "Triple!", "Four at Once!"][rows.count] }
    }

    let session: RunSession<StackFallEngine>
    private(set) var flash: Flash?
    /// Ticks for the rumble after a four-row clear.
    private(set) var rumble = 0
    @ObservationIgnored private var swipe: WellSwipe?
    @ObservationIgnored private var flashTask: Task<Void, Never>?

    init(store: SaveStore = .shared, best: BestScores = .shared) {
        session = RunSession(gameID: Self.gameID, store: store, best: best)
        session.onNewRun = { [weak self] in
            self?.swipe = nil
            self?.flashTask?.cancel()
            self?.flash = nil
        }
        session.onTick = { [weak self] seconds in self?.play { $0.tick(seconds) } }
    }

    /// Applies a change to the game, then handles any lock it caused.
    private func play(_ change: (inout StackFallEngine) -> StackFallEngine.Clear?) {
        guard let before = session.engine, !before.isOver else { return }
        let clear = session.change(saving: false, change) ?? nil
        guard let engine = session.engine, engine.locked != before.locked else { return }
        session.persist()
        if let clear, !clear.rows.isEmpty {
            Sound.pop(clear.rows.count + 1).play()
            if engine.level > before.level { Sound.star.play() }
            showFlash(clear)
        } else {
            Sound.tap.play()
        }
    }

    func rotate() { play { $0.rotate(); return nil } }
    func move(by cols: Int) { play { $0.move(by: cols); return nil } }
    func hardDrop() { Sound.whoosh.play(); play { $0.hardDrop() } }
    func hold() { Sound.tap.play(); play { $0.holdPiece(); return nil } }

    func swipeChanged(_ t: CGSize, cell: CGFloat) {
        var s = swipe ?? WellSwipe()
        play { s.changed(t, cell: cell, in: &$0); return nil }
        swipe = s
    }

    func swipeEnded(_ t: CGSize, velocity: CGSize) {
        let end = (swipe ?? WellSwipe()).ended(t, velocity: velocity)
        swipe = nil
        switch end {
        case .turn: rotate()
        case .drop: hardDrop()
        case nil: break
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
}

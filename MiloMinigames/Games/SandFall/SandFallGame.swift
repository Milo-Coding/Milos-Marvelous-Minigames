import SwiftUI
import Observation

/// UI-side state for Sand Fall: the touch gestures, sounds and clear flashes.
@MainActor
@Observable
final class SandFallGame {
    static let gameID = "sandFall"

    /// Bands that just cleared, flashing for a moment.
    struct Flash: Equatable {
        let id: Int
        let grains: [Int]
        let points: Int
        /// The highest chain among them (1 when there was no chain).
        let chain: Int
    }

    let session: RunSession<SandFallEngine>
    private(set) var flash: Flash?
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

    /// Applies a change to the game, then handles what it caused.
    private func play(_ change: (inout SandFallEngine) -> [SandFallEngine.Clear]) {
        guard let before = session.engine, !before.isOver else { return }
        let clears = session.change(saving: false, change) ?? []
        guard let engine = session.engine else { return }
        if engine.locked != before.locked { Sound.pour.play() }
        if !clears.isEmpty {
            Sound.pop(engine.chain + 1).play()
            if engine.level > before.level { Sound.star.play() }
            showFlash(clears)
        }
        if engine.locked != before.locked || !clears.isEmpty { session.persist() }
    }

    func rotate() { play { $0.rotate(); return [] } }
    func move(by cols: Int) { play { $0.move(by: cols); return [] } }
    func hardDrop() { play { $0.hardDrop() } }

    func swipeChanged(_ t: CGSize, cell: CGFloat) {
        var s = swipe ?? WellSwipe()
        play { s.changed(t, cell: cell, in: &$0); return [] }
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

    private func showFlash(_ clears: [SandFallEngine.Clear]) {
        flashTask?.cancel()
        flash = Flash(id: (flash?.id ?? 0) + 1,
                      grains: clears.flatMap(\.grains),
                      points: clears.map(\.points).reduce(0, +),
                      chain: clears.map(\.chain).max() ?? 1)
        flashTask = Task {
            try? await Task.sleep(for: .milliseconds(900))
            guard !Task.isCancelled else { return }
            flash = nil
        }
    }
}

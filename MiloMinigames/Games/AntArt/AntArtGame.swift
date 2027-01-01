import SwiftUI
import Observation

/// UI-side state for Ant Art: the clock that lets the Ants work, and the Ants
/// on screen.
@MainActor
@Observable
final class AntArtGame {
    static let gameID = "antArt"
    /// How often each Stack in the Waiting Area sends an Ant.
    static let antInterval: Duration = .milliseconds(100)
    /// Ant walk from its spot to the pixel, then off screen with it.
    static let fetchTime = 0.35
    static let carryTime = 0.5

    /// One Ant on screen.
    struct Ant: Identifiable, Equatable {
        let id: Int
        let take: AntArtEngine.Take
        /// Leaves off the left edge (or the right).
        let exitsLeft: Bool
        let born: ContinuousClock.Instant
    }

    let session: LevelSession<AntArtEngine>
    private var engine: AntArtEngine? { session.engine }
    private(set) var ants: [Ant] = []
    /// Pixels an Ant is walking to: still drawn until it picks them up.
    private(set) var claimed: Set<Int> = []
    private var antCount = 0

    init(store: SaveStore = .shared, levels: LevelStore = .shared) {
        session = LevelSession(gameID: Self.gameID, store: store, levels: levels)
        session.onNewBoard = { [weak self] in
            self?.ants = []
            self?.claimed = []
        }
    }

    /// Sends a Lane's front Stack to the Waiting Area.
    func tap(_ lane: Int) {
        if session.change({ $0.tap(lane) }) ?? nil != nil { Sound.tap.play() }
    }

    /// Lets every working Stack send an Ant, and retires Ants that are done.
    func step(now: ContinuousClock.Instant = .now) {
        guard let before = engine, !session.isPaused else { return }
        let lifetime = Duration.seconds(Self.fetchTime + Self.carryTime)
        ants.removeAll { now - $0.born > lifetime }
        let fetch = Duration.seconds(Self.fetchTime)
        claimed = Set(ants.filter { now - $0.born < fetch }.map(\.take.pixel))

        guard !before.isFinished, before.isWorking else { return }
        // With nothing left to tap, the Ants hurry up.
        let rounds = before.lanes.allSatisfy(\.isEmpty) ? 3 : 1
        let takes = session.change(saving: false) { e in (0..<rounds).flatMap { _ in e.step() } } ?? []
        for t in takes {
            antCount += 1
            let left = t.spot < 2 || (t.spot == 2 && antCount.isMultiple(of: 2))
            ants.append(Ant(id: antCount, take: t, exitsLeft: left, born: now))
            claimed.insert(t.pixel)
        }
        let done = before.waiting.count { $0 != nil } - (engine?.waiting.count { $0 != nil } ?? 0)
        if done > 0 { Sound.pop(done).play() }
    }

    /// Keeps the Ants going for as long as the view's task runs.
    func runClock() async {
        var steps = 0
        while !Task.isCancelled {
            try? await Task.sleep(for: Self.antInterval)
            step()
            steps += 1
            if steps.isMultiple(of: 30) { session.persist() }
        }
    }
}

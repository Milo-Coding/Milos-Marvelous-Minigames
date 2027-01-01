import SwiftUI
import Observation

/// UI-side state for Jam Buster: the latest Bump (for a shake) and the run of
/// quick escapes.
@MainActor
@Observable
final class JamBusterGame {
    static let gameID = "jamBuster"

    struct Bump: Equatable {
        /// Changes with every Bump so repeats still animate.
        let count: Int
        let vehicle: Int
        let blocker: Int
    }

    /// Escapes closer together than this make a run.
    private static let runGap: Duration = .seconds(1.2)

    let session = LevelSession<JamBusterEngine>(gameID: gameID)
    private(set) var lastBump: Bump?
    private var bumps = 0
    /// How many vehicles have driven out in quick succession.
    private(set) var run = 0
    private var lastEscape: ContinuousClock.Instant?

    init() {
        session.onNewBoard = { [weak self] in
            self?.lastBump = nil
            self?.run = 0
            self?.lastEscape = nil
        }
    }

    func tap(_ id: Int) {
        switch session.change({ $0.tap(id) }) {
        case let .bumped(into: b):
            bumps += 1
            run = 0
            lastBump = Bump(count: bumps, vehicle: id, blocker: b)
        case .escaped:
            let now = ContinuousClock.now
            run = lastEscape.map { now - $0 < Self.runGap } == true ? run + 1 : 1
            lastEscape = now
        case .ignored, nil: break
        }
    }
}

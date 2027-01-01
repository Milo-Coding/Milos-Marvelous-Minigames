import SwiftUI
import Observation

/// UI-side state for Jam Buster: the latest Bump (for a shake), the run of
/// quick escapes, the Save and the level progress.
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

    private let store: SaveStore
    private let levels: LevelStore
    private(set) var engine: JamBusterEngine?
    private(set) var pendingSave: JamBusterEngine?
    private(set) var lastBump: Bump?
    private var bumps = 0
    private(set) var progress: LevelProgress
    /// How many vehicles have driven out in quick succession.
    private(set) var run = 0
    private var lastEscape: ContinuousClock.Instant?
    /// Changes with every board dealt.
    private(set) var boardID = 0

    init(store: SaveStore = .shared, levels: LevelStore = .shared) {
        self.store = store
        self.levels = levels
        progress = levels.progress(for: Self.gameID)
    }

    func loadSave() {
        guard engine == nil else { return }
        pendingSave = store.load(JamBusterEngine.self, for: Self.gameID)
    }

    /// Starting another level would throw away real progress.
    var newGameNeedsConfirmation: Bool {
        (engine ?? pendingSave).map { $0.hasStarted && !$0.isFinished } ?? false
    }

    func play(_ level: Int) { start(JamBusterEngine(level: level)); persist() }

    func restart() {
        guard let engine else { return }
        play(engine.level)
    }

    func resumeSave() {
        guard let save = pendingSave else { return }
        start(save)
    }

    private func start(_ e: JamBusterEngine) {
        pendingSave = nil
        lastBump = nil
        run = 0
        lastEscape = nil
        boardID += 1
        engine = e
    }

    /// Back to the level path, keeping an unfinished level to resume.
    func showLevels() {
        persist()
        engine = nil
        loadSave()
    }

    func skip() { progress = levels.update(Self.gameID) { $0.skip() } }

    func tap(_ id: Int) {
        guard var engine, !engine.isFinished else { return }
        let result = engine.tap(id)
        self.engine = engine
        switch result {
        case let .bumped(into: b):
            bumps += 1
            run = 0
            lastBump = Bump(count: bumps, vehicle: id, blocker: b)
        case .escaped:
            let now = ContinuousClock.now
            run = lastEscape.map { now - $0 < Self.runGap } == true ? run + 1 : 1
            lastEscape = now
        case .ignored: break
        }
        if engine.isWon { progress = levels.update(Self.gameID) { $0.win(engine.level, stars: engine.stars) } }
        if engine.isLost { progress = levels.update(Self.gameID) { $0.lose(engine.level) } }
        persist()
    }

    func persist() {
        guard let engine else { return }
        if engine.isFinished {
            store.delete(Self.gameID)
        } else {
            store.save(engine, for: Self.gameID)
        }
    }
}

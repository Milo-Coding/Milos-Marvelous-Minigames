import SwiftUI
import Observation

/// UI-side state for Jam Buster: the latest Bump (for a shake), and the
/// save slot.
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

    private let store: SaveStore
    private(set) var engine: JamBusterEngine?
    private(set) var pendingSave: JamBusterEngine?
    private(set) var lastBump: Bump?
    private var bumps = 0

    init(store: SaveStore = .shared) {
        self.store = store
    }

    func loadSave() {
        guard engine == nil else { return }
        pendingSave = store.load(JamBusterEngine.self, for: Self.gameID)
    }

    var newGameNeedsConfirmation: Bool {
        (engine ?? pendingSave).map { $0.hasStarted && !$0.isFinished } ?? false
    }

    func newGame(_ difficulty: PuzzleDifficulty) {
        pendingSave = nil
        lastBump = nil
        engine = JamBusterEngine(difficulty: difficulty, seed: .random(in: .min ... .max))
        persist()
    }

    func resumeSave() {
        guard let save = pendingSave else { return }
        pendingSave = nil
        lastBump = nil
        engine = save
    }

    func abandon() {
        engine = nil
        pendingSave = nil
        lastBump = nil
        store.delete(Self.gameID)
    }

    func tap(_ id: Int) {
        guard var engine else { return }
        let result = engine.tap(id)
        self.engine = engine
        if case let .bumped(into: b) = result {
            bumps += 1
            lastBump = Bump(count: bumps, vehicle: id, blocker: b)
        }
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

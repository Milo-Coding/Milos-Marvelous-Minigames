import SwiftUI
import Observation

/// UI-side state for Ant Art: dealing boards off the main thread, the Ants
/// currently marching, and the save slot.
@MainActor
@Observable
final class AntArtGame {
    static let gameID = "antArt"

    /// One Ant on its way, for the view to animate.
    struct Ant: Identifiable, Equatable {
        let id: Int
        let trip: AntArtEngine.Trip
        let delay: Double
    }

    private let store: SaveStore
    private(set) var engine: AntArtEngine?
    private(set) var pendingSave: AntArtEngine?
    private(set) var isDealing = false
    private(set) var ants: [Ant] = []
    private var antCount = 0

    init(store: SaveStore = .shared) {
        self.store = store
    }

    func loadSave() {
        guard engine == nil else { return }
        pendingSave = store.load(AntArtEngine.self, for: Self.gameID)
    }

    var newGameNeedsConfirmation: Bool {
        (engine ?? pendingSave).map { $0.hasStarted && !$0.isFinished } ?? false
    }

    func newGame(_ difficulty: PuzzleDifficulty) {
        pendingSave = nil
        engine = nil
        ants = []
        isDealing = true
        let seed = UInt64.random(in: .min ... .max)
        Task {
            let dealt = await Task.detached(priority: .userInitiated) {
                AntArtEngine(difficulty: difficulty, seed: seed)
            }.value
            guard isDealing else { return }
            isDealing = false
            engine = dealt
            persist()
        }
    }

    func resumeSave() {
        guard let save = pendingSave else { return }
        pendingSave = nil
        ants = []
        engine = save
    }

    func abandon() {
        isDealing = false
        engine = nil
        pendingSave = nil
        ants = []
        store.delete(Self.gameID)
    }

    func tap(_ stack: Int) {
        guard var engine, engine.canTap(stack), !engine.isFinished else { return }
        let trips = engine.tap(stack)
        self.engine = engine
        let new = trips.enumerated().map { i, t in
            antCount += 1
            return Ant(id: antCount, trip: t, delay: Double(i) * 0.08)
        }
        ants += new
        let ids = Set(new.map(\.id))
        Task {
            try? await Task.sleep(for: .milliseconds(700 + 80 * new.count))
            ants.removeAll { ids.contains($0.id) }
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

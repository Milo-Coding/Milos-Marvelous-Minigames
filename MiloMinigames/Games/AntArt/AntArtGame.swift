import SwiftUI
import Observation

/// UI-side state for Ant Art: dealing boards off the main thread, the clock
/// that lets the Ants work, the Ants on screen, and the save slot.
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

    private let store: SaveStore
    private(set) var engine: AntArtEngine?
    private(set) var pendingSave: AntArtEngine?
    private(set) var isDealing = false
    private(set) var ants: [Ant] = []
    /// Pixels an Ant is walking to: still drawn until it picks them up.
    private(set) var claimed: Set<Int> = []
    private var antCount = 0
    /// The game is on screen and the app is active.
    var isOnScreen = false {
        didSet { if isOnScreen { startClock() } }
    }
    private var clockTask: Task<Void, Never>?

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
        clearAnts()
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
        clearAnts()
        engine = save
    }

    func abandon() {
        isDealing = false
        engine = nil
        pendingSave = nil
        clearAnts()
        store.delete(Self.gameID)
    }

    private func clearAnts() {
        ants = []
        claimed = []
    }

    /// Sends a Lane's front Stack to the Waiting Area.
    func tap(_ lane: Int) {
        guard var engine, engine.canTap(lane) else { return }
        engine.tap(lane)
        self.engine = engine
        persist()
    }

    /// Lets every working Stack send an Ant, and retires Ants that are done.
    func step(now: ContinuousClock.Instant = .now) {
        let lifetime = Duration.seconds(Self.fetchTime + Self.carryTime)
        ants.removeAll { now - $0.born > lifetime }
        let fetch = Duration.seconds(Self.fetchTime)
        claimed = Set(ants.filter { now - $0.born < fetch }.map(\.take.pixel))

        guard var engine, !engine.isFinished, engine.isWorking else { return }
        let takes = engine.step()
        self.engine = engine
        for t in takes {
            antCount += 1
            let left = t.spot < 2 || (t.spot == 2 && antCount.isMultiple(of: 2))
            ants.append(Ant(id: antCount, take: t, exitsLeft: left, born: now))
            claimed.insert(t.pixel)
        }
        if engine.isFinished { persist() }
    }

    private func startClock() {
        guard clockTask == nil else { return }
        clockTask = Task {
            var sinceSave: Duration = .zero
            while isOnScreen, !Task.isCancelled {
                try? await Task.sleep(for: Self.antInterval)
                step()
                sinceSave += Self.antInterval
                if sinceSave > .seconds(3) {
                    sinceSave = .zero
                    persist()
                }
            }
            clockTask = nil
        }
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

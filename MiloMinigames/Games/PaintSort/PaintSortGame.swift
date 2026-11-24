import SwiftUI
import Observation

/// UI-side state for Paint Sort: the picked-up vial, the pour animation, and
/// the save slot.
@MainActor
@Observable
final class PaintSortGame {
    static let gameID = "paintSort"

    /// A pour on screen: the source vial flies over the target and tilts.
    struct Pour: Equatable {
        enum Phase: Equatable { case lifted, over, flowing, returning }
        let from: Int
        let to: Int
        let color: Int
        var phase: Phase
    }

    private let store: SaveStore
    private(set) var engine: PaintSortEngine?
    private(set) var pendingSave: PaintSortEngine?
    private(set) var isDealing = false
    /// The vial the player picked up.
    private(set) var selected: Int?
    private(set) var pour: Pour?
    /// Each vial's frame on the board, for flying a vial to another.
    @ObservationIgnored var vialFrames: [Int: CGRect] = [:]
    private var pourTask: Task<Void, Never>?

    init(store: SaveStore = .shared) {
        self.store = store
    }

    func loadSave() {
        guard engine == nil else { return }
        pendingSave = store.load(PaintSortEngine.self, for: Self.gameID)
    }

    var newGameNeedsConfirmation: Bool {
        (engine ?? pendingSave).map { $0.hasStarted && !$0.isFinished } ?? false
    }

    func newGame(_ difficulty: PuzzleDifficulty) {
        stopPour()
        pendingSave = nil
        engine = nil
        isDealing = true
        let seed = UInt64.random(in: .min ... .max)
        Task {
            let dealt = await Task.detached(priority: .userInitiated) {
                PaintSortEngine(difficulty: difficulty, seed: seed)
            }.value
            guard isDealing else { return }
            isDealing = false
            engine = dealt
            persist()
        }
    }

    func resumeSave() {
        guard let save = pendingSave else { return }
        stopPour()
        pendingSave = nil
        engine = save
    }

    func abandon() {
        stopPour()
        isDealing = false
        engine = nil
        pendingSave = nil
        store.delete(Self.gameID)
    }

    // MARK: - Play

    /// Tap a vial to pick it up; tap another to pour into it; tap the picked
    /// one again to put it back.
    func tap(_ vial: Int) {
        guard let engine, !engine.isWon, pour == nil else { return }
        if let s = selected {
            if s == vial {
                selected = nil
            } else if engine.canPour(from: s, to: vial) {
                startPour(from: s, to: vial)
            } else {
                selected = engine.vials[vial].isEmpty ? nil : vial
            }
            return
        }
        selected = engine.vials[vial].isEmpty ? nil : vial
    }

    /// Pours straight away, without the animation (tests, and Reduce Motion).
    func pourNow(from: Int, to: Int) {
        guard var engine, (try? engine.pour(from: from, to: to)) != nil else { return }
        self.engine = engine
        selected = nil
        persist()
    }

    private func startPour(from: Int, to: Int) {
        guard let color = engine?.topRun(from)?.color else { return }
        pour = Pour(from: from, to: to, color: color, phase: .lifted)
        pourTask = Task {
            try? await Task.sleep(for: .milliseconds(16))
            withAnimation(.easeInOut(duration: 0.2)) { pour?.phase = .over }
            try? await Task.sleep(for: .milliseconds(200))
            guard !Task.isCancelled, var engine else { return }
            withAnimation(.easeInOut(duration: 0.3)) {
                pour?.phase = .flowing
                _ = try? engine.pour(from: from, to: to)
                self.engine = engine
            }
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            withAnimation(.easeInOut(duration: 0.2)) {
                pour?.phase = .returning
                selected = nil
            }
            try? await Task.sleep(for: .milliseconds(200))
            guard !Task.isCancelled else { return }
            pour = nil
            pourTask = nil
            persist()
        }
    }

    private func stopPour() {
        pourTask?.cancel()
        pourTask = nil
        pour = nil
        selected = nil
    }

    func undo() {
        guard var engine, pour == nil else { return }
        engine.undo()
        self.engine = engine
        selected = nil
        persist()
    }

    func restart() {
        guard var engine else { return }
        stopPour()
        engine.restart()
        self.engine = engine
        persist()
    }

    /// Writes the current game, or clears the slot once it's finished.
    func persist() {
        guard let engine else { return }
        if engine.isFinished {
            store.delete(Self.gameID)
        } else {
            store.save(engine, for: Self.gameID)
        }
    }
}

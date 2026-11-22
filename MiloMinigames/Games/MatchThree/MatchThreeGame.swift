import SwiftUI
import Observation

/// UI-side state for a MatchThree session. Plays back the engine's
/// resolution steps one at a time so swaps, clears, and falls animate.
@MainActor
@Observable
final class MatchThreeGame {
    typealias Gem = MatchThreeEngine.Gem
    static let gameID = "matchThree"

    private let store: SaveStore
    private(set) var engine: MatchThreeEngine?
    /// A saved game found on disk, offered to resume before play starts.
    private(set) var pendingSave: MatchThreeEngine?
    private(set) var cells: [Gem?] = []
    private(set) var displayedScore = 0
    private(set) var isAnimating = false
    private(set) var rejectedSwap: MatchThreeEngine.Move?
    var selected: Int?

    init(store: SaveStore = .shared) {
        self.store = store
    }

    func loadSave() {
        guard engine == nil else { return }
        pendingSave = store.load(MatchThreeEngine.self, for: Self.gameID)
    }

    /// Starting a new game now would throw away real progress.
    var newGameNeedsConfirmation: Bool {
        (engine ?? pendingSave).map { !$0.isFinished && $0.movesLeft < $0.difficulty.moves } ?? false
    }

    func newGame(_ difficulty: MatchThreeDifficulty) {
        pendingSave = nil
        start(MatchThreeEngine(difficulty: difficulty, seed: .random(in: .min ... .max)))
        persist()
    }

    func resumeSave() {
        guard let save = pendingSave else { return }
        pendingSave = nil
        start(save)
    }

    private func start(_ engine: MatchThreeEngine) {
        self.engine = engine
        cells = engine.board
        displayedScore = engine.score
        selected = nil
        isAnimating = false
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

    func tap(_ cell: Int) {
        guard !isAnimating else { return }
        if let s = selected {
            if s == cell {
                selected = nil
            } else if MatchThreeEngine.areAdjacent(s, cell) {
                selected = nil
                Task { await swap(s, cell) }
            } else {
                selected = cell
            }
        } else {
            selected = cell
        }
    }

    func swap(_ a: Int, _ b: Int) async {
        guard !isAnimating, var engine, !engine.isFinished else { return }
        selected = nil
        isAnimating = true
        defer { isAnimating = false }
        do {
            let steps = try engine.applyRecordingSteps(.init(a, b))
            self.engine = engine
            persist()
            for step in steps {
                withAnimation(.easeInOut(duration: step.kind == .fall ? 0.3 : 0.2)) {
                    cells = step.board
                    displayedScore = step.score
                }
                try? await Task.sleep(for: .milliseconds(step.kind == .fall ? 320 : 220))
            }
        } catch MatchThreeEngine.MoveError.noMatch {
            rejectedSwap = .init(a, b)
            withAnimation(.easeInOut(duration: 0.15)) { cells.swapAt(a, b) }
            try? await Task.sleep(for: .milliseconds(170))
            withAnimation(.easeInOut(duration: 0.15)) { cells.swapAt(a, b) }
            try? await Task.sleep(for: .milliseconds(170))
            rejectedSwap = nil
        } catch {
            // Not adjacent / out of range: ignore.
        }
    }
}

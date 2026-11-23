import SwiftUI
import Observation

/// How a new game is set up: a difficulty with moves and a target, or
/// unlimited (no move limit, no target).
enum MatchThreeMode: Hashable, Identifiable {
    case standard(MatchThreeDifficulty)
    case unlimited

    static let all: [MatchThreeMode] = MatchThreeDifficulty.allCases.map(Self.standard) + [.unlimited]

    var id: String { title }
    var title: String {
        switch self {
        case let .standard(d): d.title
        case .unlimited: "Unlimited"
        }
    }
    var detail: String {
        switch self {
        case let .standard(d): "\(d.targetScore.formatted()) points in \(d.moves) moves"
        case .unlimited: "No move limit, no target"
        }
    }
}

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
    /// The player ended an unlimited game; the summary card is showing.
    private(set) var runEnded = false
    /// The "Cascade ×N!" label currently showing, if any.
    private(set) var cascadeCallout: CascadeCallout?
    private var calloutCount = 0
    /// Powerups going off in the clear step on screen (cell -> powerup).
    private(set) var blasts: [Int: MatchThreeEngine.Special] = [:]

    struct CascadeCallout: Equatable {
        /// Changes with every callout, so repeats still animate and buzz.
        let id: Int
        let multiplier: Int
    }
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
        guard !runEnded else { return false }
        return (engine ?? pendingSave).map { !$0.isFinished && $0.movesPlayed > 0 } ?? false
    }

    func newGame(_ mode: MatchThreeMode) {
        pendingSave = nil
        let seed = UInt64.random(in: .min ... .max)
        switch mode {
        case let .standard(d): start(MatchThreeEngine(difficulty: d, seed: seed))
        case .unlimited: start(MatchThreeEngine(difficulty: .easy, seed: seed, unlimited: true))
        }
        persist()
    }

    /// After a win: carry on with the same board and score, without limits.
    func keepPlaying() {
        guard var engine, engine.didWin else { return }
        engine.continueUnlimited()
        self.engine = engine
        persist()
    }

    /// Ends an unlimited game: shows the summary and clears the save.
    func endUnlimitedGame() {
        guard let engine, engine.isUnlimited, !runEnded else { return }
        runEnded = true
        selected = nil
        store.delete(Self.gameID)
    }

    /// Back to the start screen (from the unlimited summary card).
    func returnToStart() {
        guard runEnded || engine?.isFinished == true else { return }
        engine = nil
        pendingSave = nil
        runEnded = false
        cascadeCallout = nil
    }

    /// Showing an end card, so the board takes no input.
    var isOver: Bool { runEnded || engine?.isFinished == true }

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
        runEnded = false
    }

    /// Writes the current game, or clears the slot once it's finished.
    func persist() {
        guard let engine else { return }
        if engine.isFinished || runEnded {
            store.delete(Self.gameID)
        } else {
            store.save(engine, for: Self.gameID)
        }
    }

    func tap(_ cell: Int) {
        guard !isAnimating, !runEnded else { return }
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

    private func showCallout(_ multiplier: Int) {
        calloutCount += 1
        withAnimation(.spring(duration: 0.3, bounce: 0.5)) {
            cascadeCallout = CascadeCallout(id: calloutCount, multiplier: multiplier)
        }
    }

    /// Lets the callout linger long enough to read, unless a newer one replaces it.
    private func hideCalloutSoon() {
        guard let shown = cascadeCallout else { return }
        Task {
            try? await Task.sleep(for: .milliseconds(1200))
            if cascadeCallout == shown {
                withAnimation(.easeOut(duration: 0.3)) { cascadeCallout = nil }
            }
        }
    }

    func swap(_ a: Int, _ b: Int) async {
        guard !isAnimating, !runEnded, var engine, !engine.isFinished else { return }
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
                    blasts = step.blasts
                }
                if step.kind == .clear, step.cascade >= 2 { showCallout(step.cascade) }
                // Linger a little on clears with a blast, so it can be seen.
                let pause = step.kind == .fall ? 320 : (step.blasts.isEmpty ? 220 : 380)
                try? await Task.sleep(for: .milliseconds(pause))
            }
            withAnimation(.easeOut(duration: 0.2)) { blasts = [:] }
            hideCalloutSoon()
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

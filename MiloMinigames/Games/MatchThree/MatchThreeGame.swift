import SwiftUI
import Observation

/// UI-side state for Match Three. Plays back the engine's resolution steps one
/// at a time so swaps, clears, and falls animate.
@MainActor
@Observable
final class MatchThreeGame {
    typealias Gem = MatchThreeEngine.Gem
    typealias Goal = MatchThreeEngine.Goal
    static let gameID = "matchThree"

    let session: LevelSession<MatchThreeEngine>
    private var engine: MatchThreeEngine? { session.engine }

    /// What's on screen, which trails the engine while a move plays out.
    struct Shown: Equatable {
        var cells: [Gem?] = []
        var score = 0
        var ice: [Int] = []
        var collected: [Int] = []
    }
    private(set) var shown = Shown()
    private(set) var isAnimating = false
    private(set) var rejectedSwap: MatchThreeEngine.Move?
    /// The "Cascade ×N!" label currently showing, if any.
    private(set) var cascadeCallout: CascadeCallout?
    private var calloutCount = 0
    /// Powerups going off in the clear step on screen (cell -> powerup).
    private(set) var blasts: [Int: MatchThreeEngine.Special] = [:]
    /// A swap that works, shown after a while without a move.
    private(set) var hint: MatchThreeEngine.Move?
    private var hintTask: Task<Void, Never>?
    private var playback: Task<Void, Never>?

    struct CascadeCallout: Equatable {
        /// Changes with every callout, so repeats still animate and buzz.
        let id: Int
        let multiplier: Int
    }
    private(set) var selected: Int?

    init(store: SaveStore = .shared, levels: LevelStore = .shared) {
        session = LevelSession(gameID: Self.gameID, store: store, levels: levels)
        session.onNewBoard = { [weak self] in self?.reset() }
    }

    private func reset() {
        playback?.cancel()
        hintTask?.cancel()
        isAnimating = false
        selected = nil
        cascadeCallout = nil
        rejectedSwap = nil
        blasts = [:]
        hint = nil
    }

    /// Shows the board as the engine has it, when it first comes on screen.
    func showBoard() {
        guard let engine else { return }
        shown = Shown(cells: engine.board, score: engine.score, ice: engine.ice, collected: engine.collected)
        waitForHint()
    }

    /// What's still missing for a Goal, as far as the screen shows.
    func missing(_ goal: Goal) -> Int {
        guard shown.cells.count > 0 else { return engine?.missing(goal) ?? 0 }
        return MatchThreeEngine.missing(goal, score: shown.score, collected: shown.collected, ice: shown.ice)
    }

    func tap(_ cell: Int) {
        guard !isAnimating, !session.isPaused else { return }
        waitForHint()
        guard let s = selected, s != cell else {
            selected = selected == cell ? nil : cell
            if selected != nil { Sound.tap.play() }
            return
        }
        if MatchThreeEngine.areAdjacent(s, cell) { swap(s, cell) } else { selected = cell }
    }

    /// Points at a move after a while, on a board nobody touches.
    private func waitForHint() {
        hintTask?.cancel()
        hint = nil
        hintTask = Task {
            try? await Task.sleep(for: .seconds(8))
            guard !Task.isCancelled, !isAnimating, !session.isPaused else { return }
            hint = engine?.legalMoves().randomElement()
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

    func swap(_ a: Int, _ b: Int) {
        guard !isAnimating, !session.isPaused, let engine, !engine.isFinished, MatchThreeEngine.areAdjacent(a, b) else { return }
        selected = nil
        hintTask?.cancel()
        hint = nil
        isAnimating = true
        let steps = session.change { try? $0.applyRecordingSteps(.init(a, b)) } ?? nil
        playback = Task {
            if let steps { await play(steps) } else { await refuse(a, b) }
            guard !Task.isCancelled else { return }
            isAnimating = false
            waitForHint()
        }
    }

    private func play(_ steps: [MatchThreeEngine.Step]) async {
        Sound.whoosh.play()
        for step in steps {
            let brokeIce = step.ice != shown.ice
            withAnimation(.easeInOut(duration: step.kind == .fall ? 0.3 : 0.2)) {
                shown = Shown(cells: step.board, score: step.score, ice: step.ice, collected: step.collected)
                blasts = step.blasts
            }
            if step.kind == .clear {
                Sound.pop(step.cascade).play()
                if brokeIce || !step.blasts.isEmpty { Sound.bump.play() }
                if step.cascade >= 2 { showCallout(step.cascade) }
            }
            // Linger a little on clears with a blast, so it can be seen.
            let pause = step.kind == .fall ? 320 : (step.blasts.isEmpty ? 220 : 380)
            try? await Task.sleep(for: .milliseconds(pause))
            guard !Task.isCancelled else { return }
        }
        withAnimation(.easeOut(duration: 0.2)) { blasts = [:] }
        hideCalloutSoon()
    }

    /// A swap that matches nothing slides there and back.
    private func refuse(_ a: Int, _ b: Int) async {
        rejectedSwap = .init(a, b)
        Sound.bump.play()
        for _ in 0..<2 {
            withAnimation(.easeInOut(duration: 0.15)) { shown.cells.swapAt(a, b) }
            try? await Task.sleep(for: .milliseconds(170))
            guard !Task.isCancelled else { return }
        }
        rejectedSwap = nil
    }
}

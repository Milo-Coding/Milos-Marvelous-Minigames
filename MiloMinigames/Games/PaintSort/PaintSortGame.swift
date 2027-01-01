import SwiftUI
import Observation

/// UI-side state for Paint Sort: the picked-up vial and the pour animation.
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

    let session = LevelSession<PaintSortEngine>(gameID: gameID)
    private var engine: PaintSortEngine? { session.engine }
    /// The vial the player picked up.
    private(set) var selected: Int?
    private(set) var pour: Pour?
    /// Each vial's frame on the board, for flying a vial to another.
    @ObservationIgnored var vialFrames: [Int: CGRect] = [:]
    private var pourTask: Task<Void, Never>?

    init() {
        session.onNewBoard = { [weak self] in self?.stopPour() }
    }

    // MARK: - Play

    /// Tap a vial to pick it up; tap another to pour into it; tap the picked
    /// one again to put it back.
    func tap(_ vial: Int) {
        guard let engine, !engine.isWon, pour == nil, !session.isPaused else { return }
        Sound.tap.play()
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

    private func startPour(from: Int, to: Int) {
        guard let color = engine?.topRun(from)?.color else { return }
        pour = Pour(from: from, to: to, color: color, phase: .lifted)
        pourTask = Task {
            try? await Task.sleep(for: .milliseconds(16))
            withAnimation(.easeInOut(duration: 0.2)) { pour?.phase = .over }
            try? await Task.sleep(for: .milliseconds(200))
            guard !Task.isCancelled else { return }
            Sound.pour.play()
            let sorted = engine?.sortedVials ?? 0
            withAnimation(.easeInOut(duration: 0.3)) {
                pour?.phase = .flowing
                session.change { _ = try? $0.pour(from: from, to: to) }
            }
            let now = engine?.sortedVials ?? 0
            if now > sorted { Sound.pop(now).play() }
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
        }
    }

    private func stopPour() {
        pourTask?.cancel()
        pourTask = nil
        pour = nil
        selected = nil
    }

    func undo() {
        guard pour == nil else { return }
        session.change { $0.undo() }
        selected = nil
    }
}

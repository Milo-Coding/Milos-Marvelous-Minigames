import SwiftUI
import Observation

/// UI-side state for Rush Rescue: the clock that lets Passengers board, the
/// Passengers on their way to a Bay, and the latest Bump or wiggle (for a
/// shake).
@MainActor
@Observable
final class RushRescueGame {
    static let gameID = "rushRescue"
    /// How often the front Passenger may board.
    static let boardInterval: Duration = .milliseconds(170)
    /// A Passenger's walk from the line to its Bay.
    static let walkTime = 0.3

    struct Bump: Equatable {
        /// Changes with every Bump so repeats still animate.
        let count: Int
        let vehicle: Int
        let blocker: Int
    }

    /// A free Vehicle that had no Bay to go to.
    struct Wiggle: Equatable {
        let count: Int
        let vehicle: Int
    }

    /// A Passenger on screen, walking from the front of the line to a Bay.
    struct Rider: Identifiable, Equatable {
        let id: Int
        let color: Int
        let bay: Int
        let born: ContinuousClock.Instant
    }

    let session = LevelSession<RushRescueEngine>(gameID: gameID)
    private(set) var lastBump: Bump?
    private(set) var lastWiggle: Wiggle?
    private(set) var riders: [Rider] = []
    private var shakes = 0
    private var riderCount = 0
    /// The game is on screen and the app is active.
    var isOnScreen = false {
        didSet { if isOnScreen { startClock() } }
    }
    private var clockTask: Task<Void, Never>?

    init() {
        session.onNewBoard = { [weak self] in
            self?.lastBump = nil
            self?.lastWiggle = nil
            self?.riders = []
        }
    }

    // MARK: - Play

    @discardableResult
    func tap(_ id: Int) -> RushRescueEngine.TapResult {
        let result = session.change { $0.tap(id) } ?? .ignored
        switch result {
        case let .bumped(into: b):
            shakes += 1
            lastBump = Bump(count: shakes, vehicle: id, blocker: b)
        case .noBay:
            shakes += 1
            lastWiggle = Wiggle(count: shakes, vehicle: id)
        case .escaped, .ignored:
            break
        }
        return result
    }

    /// Lets the front Passenger board, and retires Riders who have arrived.
    func step(now: ContinuousClock.Instant = .now) {
        if riders.contains(where: { now - $0.born > .seconds(Self.walkTime) }) { riders.removeAll { now - $0.born > .seconds(Self.walkTime) } }
        guard session.engine?.canBoard == true, let boarding = session.change(saving: false, { $0.board() }) ?? nil else { return }
        riderCount += 1
        riders.append(Rider(id: riderCount, color: boarding.color, bay: boarding.bay, born: now))
        if boarding.departed { Sound.star.play() } else { Sound.pop(session.engine?.bays[boarding.bay]?.aboard ?? 1).play() }
        if session.engine?.canBoard == false { session.persist() }
    }

    private func startClock() {
        guard clockTask == nil else { return }
        clockTask = Task {
            while isOnScreen, !Task.isCancelled {
                try? await Task.sleep(for: Self.boardInterval)
                withAnimation(.spring(duration: 0.4, bounce: 0.25)) { step() }
            }
            clockTask = nil
        }
    }
}

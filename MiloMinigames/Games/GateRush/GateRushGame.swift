import SwiftUI
import Observation

/// UI-side state for Gate Rush: the clock, steering by drag, Pause, the
/// popups that float up from gates and crates, Best scores and the save.
@MainActor
@Observable
final class GateRushGame {
    static let gameID = "gateRush"

    /// A label floating up from where something happened.
    struct Popup: Identifiable, Equatable {
        let id: Int
        let text: String
        let good: Bool
        let x: Double
        let y: Double
    }

    private let store: SaveStore
    private let best: BestScores
    private(set) var engine: GateRushEngine?
    private(set) var pendingSave: GateRushEngine?
    var isOnScreen = false {
        didSet { updateClock() }
    }
    private(set) var isPaused = false {
        didSet { updateClock() }
    }
    private(set) var popups: [Popup] = []
    private(set) var isNewBest = false
    private(set) var previousBest = 0
    /// Bumps when the squad loses shooters, for a haptic.
    private(set) var hurt = 0
    /// Where the squad was when the current drag began.
    @ObservationIgnored private var dragStartX: Double?
    /// Particles, hit flashes and shake for the road.
    @ObservationIgnored let fx = GameFX()
    @ObservationIgnored private var clockTask: Task<Void, Never>?
    @ObservationIgnored private var popupID = 0
    @ObservationIgnored private var sinceSave = 0.0

    init(store: SaveStore = .shared, best: BestScores = .shared) {
        self.store = store
        self.best = best
    }

    /// After a rules change: clears old Bests, which can't be compared.
    static func dropOutdatedResults(best: BestScores = .shared) {
        best.resetIfRulesChanged(for: gameID, rules: GateRushEngine.rules)
    }

    private var isClockRunning: Bool { isOnScreen && !isPaused && engine.map { !$0.isOver } ?? false }

    func loadSave() {
        guard engine == nil else { return }
        pendingSave = store.load(GateRushEngine.self, for: Self.gameID)
    }

    var newGameNeedsConfirmation: Bool {
        (engine ?? pendingSave).map { $0.hasStarted && !$0.isFinished } ?? false
    }

    func newGame(_ difficulty: PuzzleDifficulty) {
        start(GateRushEngine(difficulty: difficulty, seed: .random(in: .min ... .max)))
        persist()
    }

    func resumeSave() {
        guard let save = pendingSave else { return }
        start(save)
        // Resume paused, so the player has a moment to get ready.
        isPaused = true
    }

    private func start(_ e: GateRushEngine) {
        pendingSave = nil
        dragStartX = nil
        popups = []
        isNewBest = false
        previousBest = best.best(for: Self.gameID, e.difficulty)
        engine = e
        fx.reset()
        isPaused = false
        updateClock()
    }

    func abandon() {
        engine = nil
        pendingSave = nil
        popups = []
        isPaused = false
        store.delete(Self.gameID)
    }

    func pause() {
        guard let engine, !engine.isOver else { return }
        dragStartX = nil
        isPaused = true
        persist()
    }

    func resume() { isPaused = false }

    var shownBest: Int { max(previousBest, engine?.score ?? 0) }

    // MARK: - Steering

    /// Follows a drag anywhere on the road: the squad moves as far as the
    /// finger does, so the finger never has to cover it. `scale` is points
    /// per road unit.
    func dragChanged(_ translation: CGSize, scale: CGFloat) {
        guard var engine, !engine.isOver, !isPaused, scale > 0 else { return }
        let start = dragStartX ?? engine.targetX
        dragStartX = start
        engine.steer(to: start + Double(translation.width / scale) * 1.3)
        self.engine = engine
    }

    func dragEnded() { dragStartX = nil }

    /// Nudges the squad, for VoiceOver.
    func nudge(_ units: Double) {
        guard var engine, !engine.isOver, !isPaused else { return }
        engine.steer(to: engine.targetX + units)
        self.engine = engine
    }

    // MARK: - Clock

    private func step(_ seconds: Double) {
        guard var engine, !engine.isOver, !isPaused else { return }
        let events = engine.tick(seconds)
        self.engine = engine
        for e in events { show(e) }
        if engine.isOver {
            isNewBest = best.record(engine.score, for: Self.gameID, engine.difficulty)
            persist()
        }
        sinceSave += seconds
        if sinceSave > 5 {
            sinceSave = 0
            persist()
        }
    }

    private func show(_ e: GateRushEngine.Event) {
        let text: String, good: Bool
        switch e.kind {
        case .gate(let op):
            text = op.label; good = op.isGood
            let c: Color = good ? .green : .red
            fx.burst(e.x, e.y, color: c, count: 14, speed: 10...30, size: 0.4...0.8, life: 0.3...0.6, look: .spark, drag: 3)
            fx.ring(e.x, e.y, radius: 14, color: c, life: 0.4)
            if !good { fx.shake(2, for: 0.15) }
        case .reward(let r):
            text = Self.rewardName(r); good = true
            fx.burst(e.x, e.y, color: .yellow, count: 10, speed: 10...24, size: 0.4...0.7, life: 0.4...0.7, look: .dot, drag: 3)
        case .lost(let n):
            text = "−\(n)"; good = false; hurt += 1
            fx.burst(e.x, e.y, color: Color(red: 0.25, green: 0.55, blue: 1), count: min(20, 4 + n), speed: 8...20, size: 0.4...0.7,
                     life: 0.35...0.6, look: .chunk, gravity: 60, upward: 10)
            fx.shake(n >= 5 ? 5 : 3, for: 0.3)
        case .shieldBlocked:
            text = "Blocked!"; good = true
            fx.ring(e.x, e.y, radius: 10, color: .cyan, life: 0.45)
        case .killed(let kind):
            guard kind != .runner else { return }
            text = "+\(kind.points)"; good = true
        }
        popupID += 1
        let popup = Popup(id: popupID, text: text, good: good, x: e.x, y: e.y)
        popups.append(popup)
        if popups.count > 8 { popups.removeFirst() }
        Task {
            try? await Task.sleep(for: .milliseconds(900))
            popups.removeAll { $0.id == popup.id }
        }
    }

    static func rewardName(_ r: GateRushEngine.Reward) -> String {
        switch r {
        case .fireRate: "Faster Fire"
        case .damage: "More Damage"
        case .spread: "Wider Spread"
        case .shield: "Shield"
        case .recruits: "+5 Shooters"
        }
    }

    private func updateClock() {
        if isClockRunning { startClock() }
    }

    private func startClock() {
        guard clockTask == nil else { return }
        clockTask = Task {
            var last = ContinuousClock.now
            while isClockRunning, !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(16))
                let now = ContinuousClock.now
                let d = now - last
                last = now
                guard isClockRunning else { break }
                let seconds = Double(d.components.seconds) + Double(d.components.attoseconds) / 1e18
                step(min(seconds, 0.1))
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

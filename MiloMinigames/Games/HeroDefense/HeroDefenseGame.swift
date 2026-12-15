import SwiftUI
import Observation

/// UI-side state for a hero defense Minigame: the clock, the floating
/// joystick, Pause, banners, Best scores and the save.
@MainActor
@Observable
final class HeroDefenseGame {
    typealias Engine = HeroDefenseEngine

    let gameID: String
    let variant: Engine.Variant
    private let store: SaveStore
    private let best: BestScores
    private(set) var engine: Engine?
    private(set) var pendingSave: Engine?
    var isOnScreen = false {
        didSet { updateClock() }
    }
    private(set) var isPaused = false {
        didSet { updateClock() }
    }
    private(set) var banner: String?
    private(set) var isNewBest = false
    private(set) var previousBest = 0
    /// Where the current drag began and how far it has gone, for drawing
    /// the joystick.
    private(set) var stick: (origin: CGPoint, offset: CGSize)?
    /// Bumps for haptics.
    private(set) var hurt = 0
    private(set) var cheer = 0
    /// Particles, hit flashes and shake for the field.
    @ObservationIgnored let fx = GameFX()
    @ObservationIgnored private var clockTask: Task<Void, Never>?
    @ObservationIgnored private var bannerTask: Task<Void, Never>?
    @ObservationIgnored private var sinceSave = 0.0

    /// How far, in points, a drag must go to move at full speed.
    static let stickReach: CGFloat = 44

    init(gameID: String, variant: Engine.Variant, store: SaveStore = .shared, best: BestScores = .shared) {
        self.gameID = gameID
        self.variant = variant
        self.store = store
        self.best = best
    }

    private var isClockRunning: Bool { isOnScreen && !isPaused && engine.map { !$0.isOver } ?? false }

    func loadSave() {
        guard engine == nil else { return }
        pendingSave = store.load(Engine.self, for: gameID)
    }

    var newGameNeedsConfirmation: Bool {
        (engine ?? pendingSave).map { $0.hasStarted && !$0.isFinished } ?? false
    }

    func newGame(_ difficulty: PuzzleDifficulty) {
        start(Engine(variant: variant, difficulty: difficulty, seed: .random(in: .min ... .max)))
        persist()
    }

    func resumeSave() {
        guard let save = pendingSave else { return }
        start(save)
        isPaused = true
    }

    private func start(_ e: Engine) {
        pendingSave = nil
        stick = nil
        banner = nil
        isNewBest = false
        previousBest = best.best(for: gameID, e.difficulty)
        engine = e
        fx.reset()
        isPaused = false
        updateClock()
    }

    func abandon() {
        engine = nil
        pendingSave = nil
        stick = nil
        banner = nil
        isPaused = false
        store.delete(gameID)
    }

    func pause() {
        guard let engine, !engine.isOver else { return }
        releaseStick()
        isPaused = true
        persist()
    }

    func resume() { isPaused = false }

    var shownBest: Int { max(previousBest, engine?.score ?? 0) }

    // MARK: - Joystick

    func stickChanged(start: CGPoint, translation: CGSize) {
        guard var engine, !engine.isOver, !isPaused else { return }
        let len = hypot(translation.width, translation.height)
        let clamped = len > Self.stickReach
            ? CGSize(width: translation.width / len * Self.stickReach, height: translation.height / len * Self.stickReach)
            : translation
        stick = (start, clamped)
        // A small dead zone so a tap doesn't nudge the Hero.
        if len < 6 {
            engine.move(dx: 0, dy: 0)
        } else {
            engine.move(dx: clamped.width / Self.stickReach, dy: clamped.height / Self.stickReach)
        }
        self.engine = engine
    }

    func releaseStick() {
        stick = nil
        guard var engine else { return }
        engine.move(dx: 0, dy: 0)
        self.engine = engine
    }

    /// Moves the Hero a short way, for VoiceOver.
    func nudge(dx: Double, dy: Double) {
        guard var engine, !engine.isOver, !isPaused else { return }
        engine.move(dx: dx, dy: dy)
        engine.tick(0.4)
        engine.move(dx: 0, dy: 0)
        self.engine = engine
    }

    // MARK: - Clock

    private func step(_ seconds: Double) {
        guard var engine, !engine.isOver, !isPaused else { return }
        let events = engine.tick(seconds)
        self.engine = engine
        for e in events { handle(e) }
        if engine.isOver {
            isNewBest = best.record(engine.score, for: gameID, engine.difficulty)
            stick = nil
            persist()
        }
        sinceSave += seconds
        if sinceSave > 5 {
            sinceSave = 0
            persist()
        }
    }

    private func handle(_ e: Engine.Event) {
        let night = variant == .iceSurvive
        switch e {
        case .waveStarted(let n):
            if night {
                show(n % 5 == 0 ? "Night \(n): the Great Bear is out!" : "Night \(n) falls")
            } else {
                show(n % 5 == 0 ? "Wave \(n): a Warlord comes!" : "Wave \(n)")
            }
        case .waveCleared(let n):
            show(night ? "Dawn! Night \(n) survived" : "Wave \(n) cleared!")
            cheer += 1
        case .levelUp(let u, let level):
            show(u == .barricade || u == .post ? "\(Self.name(u)) \(level == 1 ? "built" : "level \(level)")" : "\(Self.name(u)) level \(level)")
            cheer += 1
        case .repaired: show("Repaired"); cheer += 1
        case .heroDown:
            show(night ? "Hero down! What it carried is lost" : "Hero down! Back in \(Int(Engine.heroRespawn)) seconds")
            hurt += 1
        case .baseHit:
            hurt += 1
            fx.shake(3)
        case .banked(let wood, let meat):
            show([wood > 0 ? "+\(wood) wood" : nil, meat > 0 ? "+\(meat) meat" : nil].compactMap { $0 }.joined(separator: " · "))
        case .stackFull:
            if banner == nil { show("Stack full: head home") }
        case .splash(let x, let y):
            fx.ring(x, y, radius: 10, color: .white.opacity(0.9), life: 0.35)
            fx.burst(x, y, color: Color(red: 0.72, green: 0.64, blue: 0.5), count: 10, speed: 6...16, size: 0.8...1.4,
                     life: 0.4...0.7, look: .smoke, drag: 4)
            fx.burst(x, y, color: Color(red: 0.45, green: 0.42, blue: 0.4), count: 6, speed: 10...22, size: 0.3...0.5,
                     life: 0.3...0.5, look: .chunk, gravity: 50, upward: 10)
            fx.shake(1.5, for: 0.15)
        }
    }

    static func name(_ u: Engine.Upgrade) -> String {
        switch u {
        case .archers: "Archers"
        case .catapult: "Catapult"
        case .frost: "Frost"
        case .walls: "Walls"
        case .hero: "Hero"
        case .tower: "Spear Tower"
        case .base: "Base"
        case .repair: "Repair"
        case .barricade: "Wall"
        case .post: "Spear Post"
        }
    }

    private func show(_ text: String) {
        bannerTask?.cancel()
        banner = text
        bannerTask = Task {
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            banner = nil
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
            store.delete(gameID)
        } else {
            store.save(engine, for: gameID)
        }
    }
}

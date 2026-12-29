import SwiftUI
import Observation

/// UI-side state for Rolling Fort: the clock, the Floor the player tapped,
/// the popups and effects, Pause, Best scores and the save.
@MainActor
@Observable
final class RollingFortGame {
    typealias Engine = RollingFortEngine
    static let gameID = "rollingFort"
    static let speeds = [1, 2, 4]
    private static let speedKey = "rollingFort.speed"

    /// A label floating up from where something happened.
    struct Popup: Identifiable, Equatable {
        let id: Int
        let text: String
        let color: Color
        let x: Double
        let y: Double
    }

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
    /// How many times faster than normal the fort runs; remembered between runs.
    var speed = speeds.first { $0 == UserDefaults.standard.integer(forKey: speedKey) } ?? 1 {
        didSet { UserDefaults.standard.set(speed, forKey: Self.speedKey) }
    }
    /// The Floor whose card is open.
    var selectedFloor: Int?
    private(set) var popups: [Popup] = []
    private(set) var isNewBest = false
    private(set) var previousBest = 0
    /// Bumps for haptics.
    private(set) var floorsLost = 0
    private(set) var booms = 0
    @ObservationIgnored let fx = GameFX()
    @ObservationIgnored private var clockTask: Task<Void, Never>?
    @ObservationIgnored private var popupID = 0
    @ObservationIgnored private var sinceSave = 0.0

    init(store: SaveStore = .shared, best: BestScores = .shared) {
        self.store = store
        self.best = best
    }

    private var isClockRunning: Bool { isOnScreen && !isPaused && engine.map { !$0.isOver } ?? false }

    func loadSave() {
        guard engine == nil else { return }
        pendingSave = store.load(Engine.self, for: Self.gameID)
    }

    var newGameNeedsConfirmation: Bool {
        (engine ?? pendingSave).map { $0.hasStarted && !$0.isFinished } ?? false
    }

    func newGame(_ difficulty: PuzzleDifficulty) {
        start(Engine(difficulty: difficulty, seed: .random(in: .min ... .max)))
        persist()
    }

    func resumeSave() {
        guard let save = pendingSave else { return }
        start(save)
        // Resume paused, so the player has a moment to get ready.
        isPaused = true
    }

    private func start(_ e: Engine) {
        pendingSave = nil
        popups = []
        selectedFloor = nil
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
        selectedFloor = nil
        isPaused = false
        store.delete(Self.gameID)
    }

    func pause() {
        guard let engine, !engine.isOver else { return }
        isPaused = true
        persist()
    }

    func resume() { isPaused = false }

    var shownBest: Int { max(previousBest, engine?.score ?? 0) }

    // MARK: - Shop

    private func change(_ body: (inout Engine) -> [Engine.Event]) {
        guard var engine, !isPaused else { return }
        let events = body(&engine)
        self.engine = engine
        for e in events { show(e) }
        if let id = selectedFloor, !engine.floors.contains(where: { $0.id == id }) { selectedFloor = nil }
        persist()
    }

    /// Opens the new Floor's card, where a Weapon can be bought for it.
    func buyFloor() {
        let before = engine?.floorCount ?? 0
        change { $0.buyFloor(); return [] }
        if let engine, engine.floorCount > before { selectedFloor = engine.floors.last?.id }
    }
    /// Closes the card, so only the choice of Weapon shows.
    func buyWeapon(_ id: Int) {
        change { $0.buyWeapon(floor: id); return [] }
        if engine?.offer != nil { selectedFloor = nil }
    }
    func choose(_ w: Engine.Weapon) { change { $0.choose(w); return [] }; selectedFloor = nil }
    func upgrade(_ id: Int) { change { $0.upgrade(floor: id); return [] } }
    func sell(_ id: Int) { change { $0.sell(floor: id); return [] }; selectedFloor = nil }
    func upgradeHero() { change { $0.upgradeHero(); return [] } }
    func upgradeEnergy() { change { $0.upgradeEnergy(); return [] } }
    func blast() { change { $0.blast() } }
    func repair() { change { $0.repair() } }

    /// Opens the card of the Floor at height `y` (in road units), or closes it.
    func tapFort(y: Double) {
        guard let engine, let i = engine.floors.indices.first(where: { Engine.floorTop($0) <= y }), y < Engine.floorTop(-1) else {
            selectedFloor = nil
            return
        }
        let id = engine.floors[i].id
        selectedFloor = selectedFloor == id ? nil : id
    }

    // MARK: - Clock

    private func step(_ seconds: Double) {
        guard var engine, !engine.isOver, !isPaused else { return }
        let events = engine.tick(seconds)
        self.engine = engine
        for e in events { show(e) }
        if let id = selectedFloor, !engine.floors.contains(where: { $0.id == id }) { selectedFloor = nil }
        if engine.isOver {
            selectedFloor = nil
            isNewBest = best.record(engine.score, for: Self.gameID, engine.difficulty)
            persist()
        }
        sinceSave += seconds
        if sinceSave > 5 {
            sinceSave = 0
            persist()
        }
    }

    private func show(_ e: Engine.Event) {
        switch e {
        case let .killed(kind, x, y, coins):
            popup("+\(coins)", .yellow, x, y - kind.radius * 2)
        case let .boom(x, y, r):
            booms += 1
            fx.burst(x, y, color: .orange, count: 12, speed: r * 2...r * 5, size: 0.6...1.2, life: 0.25...0.5, look: .spark, drag: 4)
            fx.burst(x, y, color: Color(white: 0.85), count: 6, speed: r...r * 2, size: r * 0.3...r * 0.5, life: 0.4...0.7, look: .smoke, drag: 4, upward: 6)
            fx.ring(x, y, radius: r, color: .orange, life: 0.35)
        case let .floorLost(i):
            floorsLost += 1
            let y = Engine.floorMidY(i)
            fx.burst(Engine.fortRight - 8, y, color: Color(red: 0.55, green: 0.38, blue: 0.22), count: 16, speed: 10...30, size: 0.8...1.5,
                     life: 0.5...0.9, look: .chunk, gravity: 80, drag: 1, upward: 10)
            fx.shake(5, for: 0.35)
            popup("Floor lost!", .red, Engine.fortRight + 8, y)
        case .bruteComing:
            popup("A Brute!", .red, Engine.width - 20, Engine.groundY - 30)
            fx.shake(3, for: 0.3)
        case .blast:
            fx.shake(6, for: 0.4)
            guard let engine else { return }
            for z in engine.zombies { fx.ring(z.x, z.y, radius: 6, color: .yellow, life: 0.4) }
            fx.ring(Engine.width / 2, Engine.groundY - 30, radius: 60, color: .yellow, life: 0.5)
        case .repaired:
            popup("Repaired", .green, Engine.fortRight - 4, Engine.groundY - 30)
        }
    }

    private func popup(_ text: String, _ color: Color, _ x: Double, _ y: Double) {
        popupID += 1
        let p = Popup(id: popupID, text: text, color: color, x: x, y: y)
        popups.append(p)
        if popups.count > 10 { popups.removeFirst() }
        Task {
            try? await Task.sleep(for: .milliseconds(900))
            popups.removeAll { $0.id == p.id }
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
                step(min(Double(d.components.seconds) + Double(d.components.attoseconds) / 1e18, 0.1) * Double(speed))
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

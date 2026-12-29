import SwiftUI
import Observation

/// UI-side state for Coin Bounce: the clock, buying, Pause, the "+$3"
/// popups, coin trails and the save.
@MainActor
@Observable
final class CoinBounceGame {
    typealias Engine = CoinBounceEngine
    static let gameID = "coinBounce"

    /// A label floating up from where a Coin paid. Drawn with the field, so
    /// hundreds of them cost no view updates.
    struct Popup {
        let text: String
        let x: Double
        let y: Double
        let born: Double
        static let life = 0.9
    }

    static let kindColors: [Color] = [
        Color(red: 0.71, green: 0.44, blue: 0.23), Color(red: 1, green: 0.78, blue: 0.13),
        Color(red: 0.18, green: 0.77, blue: 0.42), Color(red: 0.24, green: 0.55, blue: 1),
        Color(red: 0.94, green: 0.25, blue: 0.36), Color(red: 0.66, green: 0.93, blue: 1),
    ]

    private let store: SaveStore
    private(set) var engine: Engine?
    private(set) var pendingSave: Engine?
    private(set) var isPaused = false {
        didSet { updateClock() }
    }
    var isOnScreen = false {
        didSet { updateClock() }
    }
    /// Goes up with each purchase, for a haptic.
    private(set) var bought = 0
    @ObservationIgnored let fx = GameFX()
    @ObservationIgnored private(set) var popups: [Popup] = []
    /// Where each Coin in the drum has just been, by id.
    @ObservationIgnored private(set) var trails: [Int: [CGPoint]] = [:]
    /// When each Pad was last hit, in `fx.time`.
    @ObservationIgnored private(set) var padHits: [Int: Double] = [:]
    @ObservationIgnored private var clockTask: Task<Void, Never>?
    @ObservationIgnored private var sinceSave = 0.0

    init(store: SaveStore = .shared) {
        self.store = store
    }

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
        clear()
        engine = e
        updateClock()
    }

    func abandon() {
        engine = nil
        clear()
        store.delete(Self.gameID)
    }

    private func clear() {
        pendingSave = nil
        popups = []
        trails = [:]
        padHits = [:]
        fx.reset()
        isPaused = false
    }

    func pause() {
        guard let engine, !engine.isFinished else { return }
        isPaused = true
        persist()
    }

    func resume() { isPaused = false }

    // MARK: - Buying

    func buyPad() {
        buy { e in
            guard e.buyPad() else { return false }
            let wall = Engine.walls[Engine.padWalls[e.pads - 1]]
            padHits[e.pads - 1] = fx.time
            fx.ring((wall.padA.x + wall.padB.x) / 2, (wall.padA.y + wall.padB.y) / 2, radius: 14, color: .yellow, life: 0.45)
            return true
        }
    }

    func buyCoin() { buy { $0.buyCoin() } }

    func merge() {
        buy { e in
            guard let m = e.merge() else { return false }
            let color = Self.kindColors[m.coin.kind.rawValue]
            trails[m.coin.id] = nil
            fx.burst(m.from.x, m.from.y, color: color, count: 8, speed: 15...40, size: 0.4...0.7, life: 0.25...0.5, look: .spark)
            fx.burst(m.coin.x, m.coin.y, color: color, count: 16, speed: 20...55, size: 0.4...0.8, life: 0.3...0.6, look: .spark)
            fx.ring(m.coin.x, m.coin.y, radius: 12, color: color, life: 0.45)
            popup("\(m.coin.kind.title)!", m.coin.x, m.coin.y - 4)
            return true
        }
    }

    private func buy(_ action: (inout Engine) -> Bool) {
        guard var engine, !isPaused, action(&engine) else { return }
        self.engine = engine
        bought += 1
        persist()
    }

    private func popup(_ text: String, _ x: Double, _ y: Double) {
        popups.append(Popup(text: text, x: x, y: y, born: fx.time))
        if popups.count > 12 { popups.removeFirst() }
    }

    // MARK: - Clock

    private var isClockRunning: Bool { isOnScreen && !isPaused && engine.map { !$0.isFinished } ?? false }

    private func step(_ seconds: Double) {
        guard var engine else { return }
        for p in engine.tick(seconds) {
            padHits[p.pad] = fx.time
            popup("+$\(p.amount)", p.x, p.y - 3)
            fx.burst(p.x, p.y, color: Color(red: 1, green: 0.89, blue: 0.48), count: 4, speed: 15...35, size: 0.3...0.5, life: 0.15...0.3, look: .spark)
        }
        self.engine = engine
        var now: [Int: [CGPoint]] = [:]
        for c in engine.coins where c.state == .drum {
            now[c.id] = (trails[c.id] ?? []).suffix(13) + [CGPoint(x: c.x, y: c.y)]
        }
        trails = now
        sinceSave += seconds
        if sinceSave > 5 || engine.isFinished {
            sinceSave = 0
            persist()
        }
    }

    private func updateClock() {
        guard isClockRunning, clockTask == nil else { return }
        clockTask = Task {
            var last = ContinuousClock.now
            while isClockRunning, !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(16))
                let now = ContinuousClock.now
                let d = now - last
                last = now
                guard isClockRunning else { break }
                step(min(Double(d.components.seconds) + Double(d.components.attoseconds) / 1e18, 0.1))
            }
            clockTask = nil
        }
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

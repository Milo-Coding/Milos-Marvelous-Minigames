import SwiftUI
import Observation

/// UI-side state for Rolling Fort: the Floor the player tapped, the speed,
/// the Workshop, and the sounds, popups and effects for what happens.
@MainActor
@Observable
final class RollingFortGame {
    typealias Engine = RollingFortEngine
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

    let session = RunSession<Engine>(gameID: "rollingFort")
    let shop = UpgradeShop(gameID: "rollingFort", upgrades: Engine.upgrades)
    /// How many times faster than normal the fort runs; remembered between runs.
    var speed = speeds.first { $0 == UserDefaults.standard.integer(forKey: speedKey) } ?? 1 {
        didSet { UserDefaults.standard.set(speed, forKey: Self.speedKey) }
    }
    /// The Floor whose card is open.
    var selectedFloor: Int?
    private(set) var popups: [Popup] = []
    /// Bumps for haptics.
    private(set) var floorsLost = 0
    private(set) var booms = 0
    @ObservationIgnored let fx = GameFX()
    @ObservationIgnored private var popupID = 0
    @ObservationIgnored private var sinceSave = 0.0

    init() {
        session.onNewRun = { [weak self] in
            self?.popups = []
            self?.selectedFloor = nil
            self?.fx.reset()
        }
        session.onRunEnd = { [weak self] in self?.shop.earn($0.scrap) }
        session.onTick = { [weak self] in self?.step($0) }
    }

    func play() { session.play(Engine(perks: shop.progress.levels)) }

    func cycleSpeed() {
        speed = Self.speeds[((Self.speeds.firstIndex(of: speed) ?? 0) + 1) % Self.speeds.count]
        Sound.tap.play()
    }

    // MARK: - Shop

    private func change(saving: Bool = true, _ body: (inout Engine) -> [Engine.Event]) {
        let events = session.change(saving: saving, body) ?? []
        for e in events { show(e) }
        if let id = selectedFloor, session.engine?.floors.contains(where: { $0.id == id }) != true { selectedFloor = nil }
    }

    private func buy(_ body: (inout Engine) -> Void) {
        let before = session.engine?.coins
        change { body(&$0); return [] }
        if session.engine?.coins != before { Sound.buy.play() }
    }

    /// Opens the new Floor's card, where a Weapon can be bought for it.
    func buyFloor() {
        let before = session.engine?.floorCount ?? 0
        buy { $0.buyFloor() }
        if let engine = session.engine, engine.floorCount > before { selectedFloor = engine.floors.last?.id }
    }
    /// Closes the card, so only the choice of Weapon shows.
    func buyWeapon(_ id: Int) {
        buy { $0.buyWeapon(floor: id) }
        if session.engine?.offer != nil { selectedFloor = nil }
    }
    func choose(_ w: Engine.Weapon) { change { $0.choose(w); return [] }; selectedFloor = nil; Sound.star.play() }
    func upgrade(_ id: Int) { buy { $0.upgrade(floor: id) } }
    func sell(_ id: Int) { buy { $0.sell(floor: id) }; selectedFloor = nil }
    func upgradeHero() { buy { $0.upgradeHero() } }
    func upgradeEnergy() { buy { $0.upgradeEnergy() } }
    func blast() { change { $0.blast() } }
    func repair() { change { $0.repair() } }

    /// Opens the card of the Floor at height `y` (in road units), or closes it.
    func tapFort(y: Double) {
        guard let engine = session.engine, let i = engine.floors.indices.first(where: { Engine.floorTop($0) <= y }), y < Engine.floorTop(-1) else {
            selectedFloor = nil
            return
        }
        let id = engine.floors[i].id
        selectedFloor = selectedFloor == id ? nil : id
    }

    // MARK: - Clock

    private func step(_ seconds: Double) {
        sinceSave += seconds
        let saves = sinceSave > 5
        if saves { sinceSave = 0 }
        change(saving: saves) { $0.tick(seconds * Double(speed)) }
    }

    private func show(_ e: Engine.Event) {
        switch e {
        case let .killed(kind, x, y, coins):
            popup("+\(coins)", .yellow, x, y - kind.radius * 2)
            if kind == .brute { Sound.star.play() }
        case let .boom(x, y, r):
            booms += 1
            fx.burst(x, y, color: .orange, count: 12, speed: r * 2...r * 5, size: 0.6...1.2, life: 0.25...0.5, look: .spark, drag: 4)
            fx.burst(x, y, color: Color(white: 0.85), count: 6, speed: r...r * 2, size: r * 0.3...r * 0.5, life: 0.4...0.7, look: .smoke, drag: 4, upward: 6)
            fx.ring(x, y, radius: r, color: .orange, life: 0.35)
        case let .floorLost(i):
            floorsLost += 1
            Sound.bump.play()
            let y = Engine.floorMidY(i)
            fx.burst(Engine.fortRight - 8, y, color: Color(red: 0.55, green: 0.38, blue: 0.22), count: 16, speed: 10...30, size: 0.8...1.5,
                     life: 0.5...0.9, look: .chunk, gravity: 80, drag: 1, upward: 10)
            fx.shake(5, for: 0.35)
            popup("Floor lost!", .red, Engine.fortRight + 8, y)
        case .bruteComing:
            Sound.whoosh.play()
            popup("A Brute!", .red, Engine.width - 20, Engine.groundY - 30)
            fx.shake(3, for: 0.3)
        case .blast:
            Sound.bump.play()
            fx.shake(6, for: 0.4)
            guard let engine = session.engine else { return }
            for z in engine.zombies { fx.ring(z.x, z.y, radius: 6, color: .yellow, life: 0.4) }
            fx.ring(Engine.width / 2, Engine.groundY - 30, radius: 60, color: .yellow, life: 0.5)
        case .zap:
            break // Drawn from the Floor itself.
        case let .splat(x, y):
            fx.burst(x, y, color: Color(red: 0.6, green: 0.85, blue: 0.25), count: 8, speed: 8...20, size: 0.5...1, life: 0.3...0.5, look: .dot, gravity: 40, drag: 2)
        case .repaired:
            Sound.pop3.play()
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
}

import SwiftUI
import Observation

/// UI-side state for a hero defense Minigame: the floating joystick, the
/// Workshop, banners, and the sounds and effects for what happens.
@MainActor
@Observable
final class HeroDefenseGame {
    typealias Engine = HeroDefenseEngine

    let variant: Engine.Variant
    let session: RunSession<Engine>
    let shop: UpgradeShop
    /// What just happened, in words. The id lets the same words show twice.
    private(set) var banner: (id: Int, text: String)?
    /// Where the current drag began and how far it has gone, for drawing
    /// the joystick.
    private(set) var stick: (origin: CGPoint, offset: CGSize)?
    /// Bumps for haptics.
    private(set) var hurt = 0
    private(set) var cheer = 0
    /// Particles, hit flashes and shake for the field.
    @ObservationIgnored let fx = GameFX()
    /// Numbers floating up from where something was earned.
    @ObservationIgnored var popups: [(text: String, color: Color, x: Double, y: Double, at: Double)] = []
    @ObservationIgnored private var bannerTask: Task<Void, Never>?
    @ObservationIgnored private var sinceSave = 0.0
    @ObservationIgnored private var isNudging = false

    /// How far, in points, a drag must go to move at full speed.
    static let stickReach: CGFloat = 44

    init(gameID: String, variant: Engine.Variant) {
        self.variant = variant
        session = RunSession(gameID: gameID)
        shop = UpgradeShop(gameID: gameID, upgrades: Engine.upgrades(variant))
        session.onNewRun = { [weak self] in
            self?.stick = nil
            self?.banner = nil
            self?.popups = []
            self?.fx.reset()
        }
        session.onRunEnd = { [weak self] in self?.shop.earn($0.reward) }
        session.onTick = { [weak self] in self?.step($0) }
    }

    func play() { session.play(Engine(variant: variant, perks: shop.progress.levels)) }

    // MARK: - Joystick

    func stickChanged(start: CGPoint, translation: CGSize) {
        guard let engine = session.engine, !engine.isOver, !session.isPaused else { stick = nil; return }
        let len = hypot(translation.width, translation.height), reach = Self.stickReach, k = len > reach ? reach / len : 1
        let offset = CGSize(width: translation.width * k, height: translation.height * k)
        stick = (start, offset)
        // A small dead zone so a tap doesn't nudge the Hero.
        steer(len < 6 ? .zero : CGSize(width: offset.width / reach, height: offset.height / reach))
    }

    func releaseStick() {
        stick = nil
        steer(.zero)
    }

    private func steer(_ d: CGSize) {
        session.change(saving: false) { $0.move(dx: Double(d.width), dy: Double(d.height)) }
    }

    /// Moves the Hero a short way, for VoiceOver.
    func nudge(dx: Double, dy: Double) {
        isNudging = true
        defer { isNudging = false }
        steer(CGSize(width: dx, height: dy))
        step(0.4)
        steer(.zero)
    }

    // MARK: - Clock

    private func step(_ seconds: Double) {
        sinceSave += seconds
        let saves = sinceSave > 5
        if saves { sinceSave = 0 }
        // A finger lifted while paused, or a resumed Save, mustn't leave the Hero walking.
        let isSteered = stick != nil || isNudging
        let events = session.change(saving: saves) { engine -> [Engine.Event] in
            if !isSteered { engine.move(dx: 0, dy: 0) }
            return engine.tick(seconds)
        }
        for e in events ?? [] { handle(e) }
        if session.engine?.isOver == true { stick = nil }
    }

    private func handle(_ e: Engine.Event) {
        let isIce = variant == .iceSurvive
        switch e {
        case .waveStarted(let n):
            if isIce {
                show(n % 5 == 0 ? "Night \(n): the Great Bear is out!" : "Night \(n) falls")
            } else {
                show(n % 5 == 0 ? "Wave \(n): a Warlord comes!" : "Wave \(n)")
            }
            Sound.whoosh.play()
        case .waveCleared(let n):
            show(isIce ? "Dawn! Night \(n) survived" : "Wave \(n) cleared!")
            cheer += 1
            Sound.star.play()
        case .levelUp(let u, let level):
            show(u == .base ? "\(variant.baseNames[level - 1]) built! New plots are open" : "\(Self.name(u, isIce)) \(level == 1 ? "ready" : "level \(level)")")
            cheer += 1
            (u == .base ? Sound.win : .buy).play()
            if u == .base { celebrate() }
        case .cleared(let side):
            show("\(side.name) cleared! Watch its road")
            cheer += 1
            Sound.win.play()
        case .earned(let r, let n, let x, let y):
            let color: Color = switch r { case .gold: .yellow; case .wood: Color(red: 0.95, green: 0.75, blue: 0.5); case .meat: Color(red: 1, green: 0.55, blue: 0.5) }
            popups.removeAll { fx.time - $0.at > 1 }
            popups.append(("+\(n)", color, x, y - 9, fx.time))
        case .rescued:
            show("Survivor rescued!")
            cheer += 1
            Sound.star.play()
        case .noRoom: show("No room: build a Shelter first")
        case .fireOut:
            show("The fire is dying! Bring wood")
            hurt += 1
            Sound.bump.play()
        case .repaired:
            show("Repaired")
            cheer += 1
            Sound.pop3.play()
        case .heroDown:
            show(isIce ? "Hero down! What it carried is lost" : "Hero down! Back in \(Int(Engine.heroRespawn)) seconds")
            hurt += 1
            Sound.bump.play()
        case .baseHit:
            hurt += 1
            fx.shake(3)
        case .banked(let wood, let meat):
            show([wood > 0 ? "+\(wood) wood" : nil, meat > 0 ? "+\(meat) meat" : nil].compactMap { $0 }.joined(separator: " · "))
            Sound.pop2.play()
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

    /// Dust and sparks all around a Base that just grew.
    private func celebrate() {
        guard let e = session.engine else { return }
        for k in 0..<10 {
            let a = Double(k) / 10 * 2 * .pi
            fx.burst(e.baseX + cos(a) * e.baseRadius, e.baseY + sin(a) * e.baseRadius, color: .white, count: 4, speed: 4...12, size: 0.9...1.6, life: 0.5...0.9, look: .smoke, drag: 3)
        }
        fx.ring(e.baseX, e.baseY, radius: e.baseRadius * 2.4, color: .yellow, life: 0.7)
    }

    nonisolated static func name(_ u: Engine.Upgrade, _ isIce: Bool) -> String {
        switch u {
        case .base: isIce ? "Furnace" : "Base"
        case .hero: "Hero"
        case .archers: "Archers"
        case .walls: "Walls"
        case .catapult: "Catapult"
        case .frost: "Frost"
        case .ballista: "Ballista"
        case .land: "Clear"
        case .mine: "Gold Mine"
        case .camp: "Archer Camp"
        case .tower: "Watchtower"
        case .sawmill: "Sawmill"
        case .hut: "Hunter's Hut"
        case .shelter: "Shelter"
        case .repair: "Repair"
        case .barricade: "Wall"
        }
    }

    private func show(_ text: String) {
        bannerTask?.cancel()
        banner = ((banner?.id ?? 0) + 1, text)
        bannerTask = Task {
            try? await Task.sleep(for: .seconds(2.2))
            guard !Task.isCancelled else { return }
            banner = nil
        }
    }
}

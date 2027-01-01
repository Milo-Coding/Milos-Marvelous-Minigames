import SwiftUI
import Observation

/// UI-side state for Gate Rush: the run, steering by drag, and the sounds,
/// effects and popups for what happens on the road.
@MainActor
@Observable
final class GateRushGame {
    /// A label floating up from where something happened.
    struct Popup: Identifiable, Equatable {
        let id: Int
        let text: String
        let good: Bool
        let x: Double
        let y: Double
    }

    let session = RunSession<GateRushEngine>(gameID: "gateRush")
    private(set) var popups: [Popup] = []
    /// Bumps when the squad loses shooters, for a haptic.
    private(set) var hurt = 0
    /// Where the squad was when the current drag began.
    @ObservationIgnored private var dragStartX: Double?
    /// Particles, hit flashes and shake for the road.
    @ObservationIgnored let fx = GameFX()
    @ObservationIgnored private var popupID = 0
    @ObservationIgnored private var sinceSave = 0.0

    init() {
        session.onNewRun = { [weak self] in
            self?.popups = []
            self?.dragStartX = nil
            self?.fx.reset()
        }
        session.onTick = { [weak self] in self?.step($0) }
    }

    // MARK: - Steering

    /// Follows a drag anywhere on the road: the squad moves a little further
    /// than the finger does, so the finger never has to cover it. `scale` is
    /// points per road unit.
    func dragChanged(_ translation: CGSize, scale: CGFloat) {
        guard let engine = session.engine, scale > 0 else { return }
        let start = dragStartX ?? engine.targetX
        dragStartX = start
        session.change(saving: false) { $0.steer(to: start + Double(translation.width / scale) * 1.3) }
    }

    func dragEnded() { dragStartX = nil }

    /// Nudges the squad, for VoiceOver.
    func nudge(_ units: Double) {
        session.change(saving: false) { $0.steer(to: $0.targetX + units) }
    }

    // MARK: - Time

    private func step(_ seconds: Double) {
        sinceSave += seconds
        let saves = sinceSave > 5
        if saves { sinceSave = 0 }
        let events = session.change(saving: saves) { engine in
            // The engine takes at most 0.05 seconds at a time.
            engine.tick(seconds / 2) + engine.tick(seconds / 2)
        }
        for e in events ?? [] { show(e) }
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
            (good ? Sound.pop3 : .bump).play()
        case .charged(let op):
            fx.ring(e.x, e.y, radius: 9, color: op.isGood ? .green : .orange, life: 0.25)
            return
        case .reward(let r):
            text = Self.rewardName(r); good = true
            fx.burst(e.x, e.y, color: .yellow, count: 10, speed: 10...24, size: 0.4...0.7, life: 0.4...0.7, look: .dot, drag: 3)
            Sound.buy.play()
        case .lost(let n):
            text = "−\(n)"; good = false; hurt += 1
            fx.burst(e.x, e.y, color: Color(red: 0.25, green: 0.55, blue: 1), count: min(20, 4 + n), speed: 8...20, size: 0.4...0.7,
                     life: 0.35...0.6, look: .chunk, gravity: 60, upward: 10)
            fx.shake(n >= 5 ? 5 : 3, for: 0.3)
            Sound.bump.play()
        case .shieldBlocked:
            text = "Blocked!"; good = true
            fx.ring(e.x, e.y, radius: 10, color: .cyan, life: 0.45)
            Sound.pop1.play()
        case .killed(let kind):
            guard kind != .runner else { return }
            text = "+\(kind.points)"; good = true
            (kind == .boss ? Sound.star : .pop2).play()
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

    nonisolated static func rewardName(_ r: GateRushEngine.Reward) -> String {
        switch r {
        case .fireRate: "Faster Fire"
        case .damage: "More Damage"
        case .spread: "Wider Spread"
        case .shield: "Shield"
        case .recruits: "+5 Shooters"
        }
    }
}

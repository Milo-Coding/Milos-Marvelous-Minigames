import SwiftUI
import Observation

/// UI-side state for Coin Bounce: buying, the "+$3" popups, coin trails and
/// sounds. RunSession keeps the clock, Pause and the Save.
@MainActor
@Observable
final class CoinBounceGame {
    typealias Engine = CoinBounceEngine
    
    /// A label floating up from where a Coin paid. Drawn with the field, so
    /// hundreds of them cost no view updates.
    struct Popup {
        let text: String
        let x: Double
        let y: Double
        let born: Double
        var isBig = false
        static let life = 0.9
    }

    static let kindColors: [Color] = [
        Color(red: 0.71, green: 0.44, blue: 0.23), Color(red: 1, green: 0.78, blue: 0.13),
        Color(red: 0.18, green: 0.77, blue: 0.42), Color(red: 0.24, green: 0.55, blue: 1),
        Color(red: 0.94, green: 0.25, blue: 0.36), Color(red: 0.66, green: 0.93, blue: 1),
        Color(red: 0.98, green: 0.7, blue: 0.95), Color(red: 1, green: 0.5, blue: 0.1),
    ]

    let session = RunSession<Engine>(gameID: "coinBounce")
    /// Goes up with each purchase, for a haptic.
    private(set) var bought = 0
    /// Goes up with each Jackpot, for a haptic.
    private(set) var jackpots = 0
    @ObservationIgnored let fx = GameFX()
    @ObservationIgnored private(set) var popups: [Popup] = []
    /// Where each Coin in the drum has just been, by id.
    @ObservationIgnored private(set) var trails: [Int: [CGPoint]] = [:]
    /// When each Pad was last hit, in `fx.time`.
    @ObservationIgnored private(set) var padHits: [Int: Double] = [:]
    @ObservationIgnored private var sinceSave = 0.0
    @ObservationIgnored private var sinceSound = 0.0

    init() {
        session.onNewRun = { [weak self] in self?.clear() }
        session.onTick = { [weak self] in self?.step($0) }
    }

    private func clear() {
        popups = []
        trails = [:]
        padHits = [:]
        fx.reset()
    }

    // MARK: - Buying

    func buyPad(_ kind: Engine.PadKind) {
        buy { e in
            guard e.buyPad(kind) else { return false }
            let new = e.pads.count - 1, wall = Engine.walls[Engine.padWalls[new]]
            padHits[new] = fx.time
            fx.ring((wall.padA.x + wall.padB.x) / 2, (wall.padA.y + wall.padB.y) / 2, radius: 14, color: .yellow, life: 0.45)
            return true
        }
    }

    func buyCoin() { buy { $0.buyCoin() } }

    func polish() {
        buy { e in
            guard e.polishPads() else { return false }
            for k in e.pads.indices {
                let wall = Engine.walls[Engine.padWalls[k]]
                fx.burst((wall.padA.x + wall.padB.x) / 2, (wall.padA.y + wall.padB.y) / 2, color: .white, count: 8, speed: 10...30, size: 0.4...0.7, life: 0.3...0.6, look: .spark)
            }
            return true
        }
    }

    func improvePress() {
        buy { e in
            guard e.improvePress() else { return false }
            fx.ring(10, 24, radius: 16, color: Self.kindColors[e.press.rawValue], life: 0.5)
            popup("\(e.press.title)!", 22, 16, isBig: true)
            return true
        }
    }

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
        guard session.change(action) == true else { return }
        bought += 1
        Sound.buy.play()
    }

    private func popup(_ text: String, _ x: Double, _ y: Double, isBig: Bool = false) {
        popups.append(Popup(text: text, x: x, y: y, born: fx.time, isBig: isBig))
        if popups.count > 12 { popups.removeFirst() }
    }

    // MARK: - Clock

    private func step(_ seconds: Double) {
        sinceSave += seconds
        sinceSound += seconds
        let saves = sinceSave > 5
        if saves { sinceSave = 0 }
        for p in session.change(saving: saves, { $0.tick(seconds) }) ?? [] {
            padHits[p.pad] = fx.time
            popup("+$\(p.amount.formatted())", p.x, p.y - 3, isBig: p.isBig)
            fx.burst(p.x, p.y, color: Color(red: 1, green: 0.89, blue: 0.48), count: p.isBig ? 14 : 4, speed: 15...35, size: 0.3...0.5, life: 0.15...0.3, look: .spark)
            guard let engine = session.engine else { return }
            if p.isBig, engine.pads[p.pad].kind == .jackpot, engine.pads[p.pad].hits == 0 {
                fx.ring(p.x, p.y, radius: 18, color: .yellow, life: 0.5)
                jackpots += 1
                Sound.star.play()
            } else if sinceSound > 0.16 { // Many Coins at once would only make noise.
                sinceSound = 0
                Sound.pop(p.pad + 1).play()
            }
        }
        var now: [Int: [CGPoint]] = [:]
        for c in session.engine?.coins ?? [] where c.state == .drum {
            now[c.id] = (trails[c.id] ?? []).suffix(13) + [CGPoint(x: c.x, y: c.y)]
        }
        trails = now
    }
}

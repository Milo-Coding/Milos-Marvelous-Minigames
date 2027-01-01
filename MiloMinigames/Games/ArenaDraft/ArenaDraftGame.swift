import SwiftUI
import Observation

/// UI-side state for Arena Draft: drafting, the battle's double speed, effects
/// and sounds. RunSession keeps the clock, Pause, the Best and the Save.
@MainActor
@Observable
final class ArenaDraftGame {
    typealias Engine = ArenaDraftEngine
    private static let fastKey = "arenaDraft.fast"

    let session = RunSession<Engine>(gameID: "arenaDraft")
    /// Battles play at double speed. Kept between battles and games.
    var isFast = UserDefaults.standard.bool(forKey: fastKey) {
        didSet { UserDefaults.standard.set(isFast, forKey: Self.fastKey) }
    }
    /// Particles, hit flashes and shake for the arena.
    @ObservationIgnored let fx = GameFX()

    init() {
        session.onNewRun = { [weak self] in self?.fx.reset() }
        session.onTick = { [weak self] in self?.step($0) }
    }

    func pick(_ index: Int) {
        guard let before = session.engine?.phase else { return }
        session.change { try? $0.pick(index) }
        (before == .training ? Sound.buy : .tap).play()
        if session.engine?.phase == .battle { Sound.whoosh.play() }
    }

    func proceed() { session.change { $0.proceed() } }

    private func step(_ seconds: Double) {
        guard let e = session.engine, e.phase == .battle else { return }
        let blasts = e.battle?.blasts.count ?? 0
        session.change(saving: false) { $0.tick(seconds * (isFast ? 2 : 1)) }
        guard let now = session.engine else { return }
        if (now.battle?.blasts.count ?? 0) > blasts { Sound.bump.play() }
        guard now.phase != .battle else { return }
        session.bankScore()
        session.persist()
        if !now.isFinished { (now.matchWon ? Sound.win : now.lastResult == .won ? .star : .bump).play() }
    }
}

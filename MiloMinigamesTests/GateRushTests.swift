import Foundation
import Testing
@testable import MiloMinigames

struct GateRushTests {
    typealias Engine = GateRushEngine

    static func gate(_ op: Engine.Op, x: Double, y: Double) -> Engine.Gate {
        Engine.Gate(id: 900, op: op, y: y, x: x, slide: 0, minX: x, maxX: x)
    }

    /// Runs until `done` or `limit` seconds pass.
    static func run(_ e: inout Engine, for limit: Double, until done: (Engine) -> Bool = { _ in false }) {
        var t = 0.0
        while t < limit, !done(e), !e.isOver {
            e.tick(1.0 / 60)
            t += 1.0 / 60
        }
    }

    @Test func gateOpsChangeTheSquad() {
        #expect(Engine.Op.add(5).apply(10) == 15)
        #expect(Engine.Op.subtract(3).apply(10) == 7)
        #expect(Engine.Op.multiply(2).apply(10) == 20)
        #expect(Engine.Op.divide(2).apply(9) == 4)
        #expect(Engine.Op.multiply(2).isGood && !Engine.Op.divide(2).isGood)
    }

    @Test func passingThroughAGateAppliesItOnce() {
        var e = Engine(testingSquad: 10)
        e.place(Self.gate(.multiply(2), x: 50, y: Engine.squadY - 10))
        Self.run(&e, for: 3)
        #expect(e.squad == 20)
        #expect(e.gates.allSatisfy(\.used) || e.gates.isEmpty)
    }

    @Test func aGateOffToTheSideIsMissed() {
        var e = Engine(testingSquad: 10)
        e.setSquadX(15)
        e.place(Self.gate(.add(10), x: 85, y: Engine.squadY - 10))
        Self.run(&e, for: 3)
        #expect(e.squad == 10)
    }

    @Test func badGatesCanEndTheRun() {
        var e = Engine(testingSquad: 3)
        e.place(Self.gate(.subtract(5), x: 50, y: Engine.squadY - 5))
        Self.run(&e, for: 2)
        #expect(e.squad == 0)
        #expect(e.isOver)
    }

    @Test func gatesSlideAndBounceAlongTheirTrack() {
        var e = Engine(testingSquad: 5)
        e.place(Engine.Gate(id: 1, op: .add(1), y: 0, x: 30, slide: 20, minX: 15, maxX: 35))
        // A quarter second to reach the end at 35, then back the other way.
        for _ in 0..<60 { e.tick(1.0 / 60) }
        #expect(abs(e.gates[0].x - 20) < 0.5)
        #expect(e.gates[0].slide < 0)
    }

    @Test func steeringIsLimitedBySpeedAndWalls() {
        var e = Engine(testingSquad: 5)
        e.steer(to: 500)
        e.tick(0.05)
        #expect(e.squadX == 50 + Engine.steerSpeed * 0.05)
        Self.run(&e, for: 1)
        #expect(e.squadX == Engine.width - 4)
    }

    @Test func theSquadShootsDownEnemiesAhead() {
        var e = Engine(testingSquad: 10)
        e.place(Engine.Enemy(id: 1, kind: .runner, x: 50, y: 40, hp: 3, maxHP: 3))
        Self.run(&e, for: 3) { $0.enemies.isEmpty }
        #expect(e.kills == 1)
        #expect(e.squad == 10)
        #expect(e.score >= Engine.EnemyKind.runner.points)
    }

    @Test func anEnemyThatReachesTheSquadTakesShooters() {
        var e = Engine(testingSquad: 20)
        e.place(Engine.Enemy(id: 1, kind: .brute, x: 50, y: Engine.squadY - 2, hp: 9999, maxHP: 9999))
        e.tick(1.0 / 60)
        #expect(e.squad == 20 - Engine.EnemyKind.brute.bite)
        #expect(e.enemies.isEmpty)
    }

    @Test func aShieldBlocksOneHitButNotABoss() {
        var e = Engine(testingSquad: 20)
        e.place(Engine.Crate(id: 1, reward: .shield, x: 50, y: 60, hp: 1))
        Self.run(&e, for: 2) { $0.shields > 0 }
        #expect(e.shields == 1)
        e.place(Engine.Enemy(id: 2, kind: .brute, x: e.squadX, y: Engine.squadY - 2, hp: 9999, maxHP: 9999))
        e.tick(1.0 / 60)
        #expect(e.squad == 20 && e.shields == 0)
        e.place(Engine.Enemy(id: 3, kind: .boss, x: e.squadX, y: Engine.squadY - 2, hp: 9999, maxHP: 9999))
        e.tick(1.0 / 60)
        #expect(e.isOver)
    }

    @Test(arguments: [(100, 50), (75, 37), (30, 10), (20, 0)])
    func aBossTakesHalfTheSquadAndAtLeastTwenty(_ before: Int, _ after: Int) {
        var e = Engine(testingSquad: before)
        e.place(Engine.Enemy(id: 1, kind: .boss, x: 50, y: Engine.squadY - 2, hp: 9999, maxHP: 9999))
        e.tick(1.0 / 60)
        #expect(e.squad == after)
        #expect(e.boss == nil && e.bosses == 0 && e.killPoints == 0)
        #expect(e.isOver == (after == 0))
    }

    @Test(arguments: Engine.Reward.allCases)
    func shootingACrateGivesItsReward(_ reward: Engine.Reward) {
        var e = Engine(testingSquad: 5)
        e.place(Engine.Crate(id: 1, reward: reward, x: 50, y: 60, hp: 2))
        Self.run(&e, for: 3) { $0.crates.isEmpty }
        switch reward {
        case .fireRate: #expect(e.fireRateLevel == 1)
        case .damage: #expect(e.damageLevel == 1)
        case .spread: #expect(e.spreadLevel == 1)
        case .shield: #expect(e.shields == 1)
        case .recruits: #expect(e.squad == 10)
        }
    }

    @Test func upgradesMakeTheSquadStronger() {
        let e = Engine(testingSquad: 10)
        var f = e
        f.place(Engine.Crate(id: 1, reward: .fireRate, x: 50, y: 60, hp: 1))
        Self.run(&f, for: 2) { $0.crates.isEmpty }
        #expect(f.fireInterval < e.fireInterval)
        #expect(Engine(testingSquad: 40).volleyDamage > e.volleyDamage)
    }

    @Test func shootingAGateRaisesItsNumber() {
        var e = Engine(testingSquad: 30)
        e.place(Self.gate(.subtract(2), x: 50, y: 20))
        Self.run(&e, for: 20) { $0.gates.first?.used ?? true }
        // It passed zero on the way up, and stopped at the most it can gain.
        #expect(e.squad == 30 + Engine.maxCharge - 1)
    }

    @Test func multiplyingGatesDontCharge() {
        #expect(Engine.Op.multiply(2).raised == nil && Engine.Op.divide(2).raised == nil)
        #expect(Engine.Op.subtract(1).raised == .add(1))
    }

    @Test func aPowerGateGivesItsUpgradeAndLeavesTheSquad() {
        var e = Engine(testingSquad: 10)
        var g = Self.gate(.add(0), x: 50, y: Engine.squadY - 10)
        g.prize = .damage
        e.place(g)
        Self.run(&e, for: 2)
        #expect(e.squad == 10 && e.damageLevel == 1)
    }

    @Test func beatingABossEarnsPowerGates() {
        var e = Engine(testingSquad: 10)
        e.place(Engine.Enemy(id: 1, kind: .boss, x: 50, y: 60, hp: 1, maxHP: 1))
        Self.run(&e, for: 2) { $0.bosses > 0 }
        #expect(e.prizesDue == 1)
    }

    @Test func aChargerRushesStraightDownItsLane() {
        var e = Engine(testingSquad: 10)
        e.setSquadX(90)
        e.place(Engine.Enemy(id: 1, kind: .charger, x: 20, y: Engine.chargeLine, hp: 999, maxHP: 999))
        Self.run(&e, for: 0.5)
        #expect(e.enemies[0].x == 20)
        #expect(e.enemies[0].y > Engine.chargeLine + 40)
    }

    @Test func aBossComesEveryFewSegments() {
        var e = Engine(seed: 5)
        Self.run(&e, for: 400) { $0.segments >= Engine.segmentsPerBoss }
        #expect(e.segments >= Engine.segmentsPerBoss)
        #expect(e.boss != nil || e.bosses > 0 || e.isOver)
    }

    @Test func resumesWithTheSameFuture() throws {
        var a = Engine(seed: 77)
        Self.run(&a, for: 6)
        var b = try JSONDecoder().decode(Engine.self, from: JSONEncoder().encode(a))
        #expect(a == b)
        for _ in 0..<300 {
            a.tick(1.0 / 60)
            b.tick(1.0 / 60)
        }
        #expect(a == b)
    }
}

/// A simple bot: steers through the best gate ahead, else toward crates,
/// else to the middle. Used to keep a run's length in a sensible range.
struct GateRushBalanceTests {
    typealias Engine = GateRushEngine

    static func botRun(seed: UInt64, limit: Double = 1200) -> (engine: Engine, seconds: Double) {
        var e = Engine(seed: seed)
        var t = 0.0
        while t < limit, !e.isOver {
            let ahead = e.gates.filter { !$0.used && $0.y < Engine.squadY && $0.y > Engine.squadY - 70 }
            if let best = ahead.max(by: { $0.op.apply(e.squad) < $1.op.apply(e.squad) }) {
                e.steer(to: best.x)
            } else if let crate = e.crates.filter({ $0.y < Engine.squadY - 30 }).max(by: { $0.y < $1.y }) {
                e.steer(to: crate.x)
            } else {
                e.steer(to: Engine.width / 2)
            }
            e.tick(1.0 / 30)
            t += 1.0 / 30
        }
        return (e, t)
    }

    @Test func squadsDontSnowball() {
        // Taking every best gate, a squad is still well short of full after a minute and a half.
        let squads = (1...9).map { Self.botRun(seed: UInt64($0), limit: 90).engine.squad }.sorted()
        #expect(squads[4] < Engine.maxSquad / 2)
    }

    @Test func aRunLastsSomeMinutesButNotForever() {
        let runs = (1...9).map { Self.botRun(seed: UInt64($0)) }.sorted { $0.seconds < $1.seconds }
        print("BOT", runs.map { "\(Int($0.seconds))s \($0.engine.meters)m b\($0.engine.bosses) q\($0.engine.squad)" })
        #expect((120...900).contains(runs[4].seconds))
    }
}

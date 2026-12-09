import Foundation
import Testing
@testable import MiloMinigames

struct HeroDefenseTests {
    typealias Engine = HeroDefenseEngine

    static func run(_ e: inout Engine, for limit: Double, until done: (Engine) -> Bool = { _ in false }) {
        var t = 0.0
        while t < limit, !done(e), !e.isOver {
            e.tick(1.0 / 30)
            t += 1.0 / 30
        }
    }

    static func enemy(_ kind: Engine.EnemyKind, x: Double, y: Double, hp: Double? = nil, id: Int = 1000) -> Engine.Enemy {
        let h = hp ?? kind.baseHP
        return Engine.Enemy(id: id, kind: kind, x: x, y: y, hp: h, maxHP: h)
    }

    @Test func standingOnAPadSpendsGoldOnIt() throws {
        var e = Engine(difficulty: .medium, seed: 1)
        let pad = try #require(e.pad(.catapult))
        let cost = try #require(e.cost(.catapult))
        e.addGold(cost + 5)
        e.setHero(x: pad.x, y: pad.y)
        Self.run(&e, for: 3) { $0.level(.catapult) == 1 }
        #expect(e.level(.catapult) == 1)
        #expect(e.gold == 5)
        #expect(try #require(e.cost(.catapult)) > cost)
    }

    @Test func goldIsKeptInThePadUntilTheLevelIsPaidFor() throws {
        var e = Engine(difficulty: .medium, seed: 1)
        let pad = try #require(e.pad(.frost))
        e.addGold(10)
        e.setHero(x: pad.x, y: pad.y)
        Self.run(&e, for: 2)
        #expect(e.gold == 0)
        #expect(e.pad(.frost)?.paid == 10)
        #expect(e.level(.frost) == 0)
    }

    @Test func upgradesStopAtTheTop() throws {
        var e = Engine(difficulty: .medium, seed: 1)
        let pad = try #require(e.pad(.hero))
        e.addGold(100_000)
        e.setHero(x: pad.x, y: pad.y)
        Self.run(&e, for: 30) { $0.cost(.hero) == nil }
        #expect(e.level(.hero) == Engine.maxLevel)
        #expect(e.cost(.hero) == nil)
    }

    @Test func aPadRestsAfterALevelBeforeTakingMore() throws {
        var e = Engine(difficulty: .medium, seed: 1)
        let pad = try #require(e.pad(.frost))
        e.addGold(10_000)
        e.setHero(x: pad.x, y: pad.y)
        Self.run(&e, for: 3) { $0.level(.frost) == 1 }
        let gold = e.gold
        #expect(e.pad(.frost)?.rest ?? 0 > 0)
        // Still resting: nothing more poured in.
        Self.run(&e, for: Engine.padRest / 2)
        #expect(e.gold == gold)
        #expect(e.pad(.frost)?.paid == 0)
        // Stepping off and back on doesn't skip the rest.
        e.setHero(x: 5, y: 5)
        e.tick(1.0 / 30)
        e.setHero(x: pad.x, y: pad.y)
        e.tick(1.0 / 30)
        #expect(e.gold == gold)
        Self.run(&e, for: Engine.padRest)
        #expect(e.gold < gold)
    }

    @Test func levelsSevenToTenCostLessSteeply() throws {
        let e = Engine(difficulty: .medium, seed: 1)
        var pad = try #require(e.pad(.archers))
        var costs: [Int] = []
        for l in 0..<Engine.maxLevel {
            pad.level = l
            costs.append(try #require(e.price(pad)).amount)
        }
        pad.level = Engine.maxLevel
        #expect(e.price(pad) == nil)
        #expect(Engine.maxLevel == 10)
        let early = Double(costs[5]) / Double(costs[4])
        let late = Double(costs[9]) / Double(costs[8])
        #expect(abs(early - 1.65) < 0.05)
        #expect(abs(late - 1.45) < 0.05)
    }

    @Test func enemiesToughenFasterOnHarderDifficulties() {
        let easy = Engine(difficulty: .easy, seed: 1)
        let hard = Engine(difficulty: .hard, seed: 1)
        for e in [easy, hard] {
            #expect(e.hpScale(wave: 15) / e.hpScale(wave: 14) > e.hpScale(wave: 5) / e.hpScale(wave: 4))
            #expect(e.dpsScale(wave: 10) > e.dpsScale(wave: 1))
        }
        #expect(hard.hpScale(wave: 12) / hard.hpScale(wave: 1) > easy.hpScale(wave: 12) / easy.hpScale(wave: 1))
        #expect(easy.bounty(.raider, wave: 20) > easy.bounty(.raider, wave: 1))
    }

    @Test func wallsRaiseAndRepairTheBase() throws {
        var e = Engine(difficulty: .medium, seed: 1)
        let before = e.baseMaxHP
        let pad = try #require(e.pad(.walls))
        e.addGold(1000)
        e.setHero(x: pad.x, y: pad.y)
        Self.run(&e, for: 3) { $0.level(.walls) == 2 }
        #expect(e.baseMaxHP > before)
        #expect(e.baseHP == e.baseMaxHP)
    }

    @Test func theHeroShootsEnemiesAndTheyDropGold() {
        var e = Engine(difficulty: .medium, seed: 1)
        e.setHero(x: 30, y: 30)
        e.place(Self.enemy(.raider, x: 30, y: 60))
        Self.run(&e, for: 5) { $0.kills > 0 }
        #expect(e.kills == 1)
        #expect(e.pickups.count == 1)
        #expect(e.pickups[0].value == Engine.EnemyKind.raider.bounty)
    }

    @Test func ridingOverGoldPicksItUp() {
        var e = Engine(difficulty: .medium, seed: 1)
        e.setHero(x: 30, y: 30)
        e.place(Self.enemy(.raider, x: 30, y: 60, hp: 1))
        Self.run(&e, for: 3) { !$0.pickups.isEmpty }
        e.move(dx: 0, dy: 1)
        Self.run(&e, for: 3) { $0.gold > 0 }
        #expect(e.gold == Engine.EnemyKind.raider.bounty)
        #expect(e.pickups.isEmpty)
    }

    @Test func enemiesWalkToTheBaseAndWearItDown() {
        var e = Engine(difficulty: .medium, seed: 1)
        e.setHero(x: 5, y: 5)
        e.place(Self.enemy(.brute, x: Engine.baseX, y: Engine.baseY + 20, hp: 1e9))
        let before = e.baseHP
        Self.run(&e, for: 6)
        #expect(e.baseHP < before)
    }

    @Test func theGameEndsWhenTheBaseFalls() {
        var e = Engine(difficulty: .medium, seed: 1)
        e.setHero(x: 5, y: 5)
        for k in 0..<6 {
            e.place(Self.enemy(.warlord, x: Engine.baseX + Double(k), y: Engine.baseY + 18, hp: 1e9, id: 2000 + k))
        }
        Self.run(&e, for: 60)
        #expect(e.isOver)
        #expect(e.baseHP == 0)
        #expect(e.score == e.wavesSurvived)
    }

    @Test func aDownedHeroComesBackAtTheBase() {
        var e = Engine(difficulty: .medium, seed: 1)
        e.setHero(x: 20, y: 20)
        e.place(Self.enemy(.warlord, x: 22, y: 20, hp: 1e9))
        Self.run(&e, for: 20) { !$0.isHeroUp }
        #expect(!e.isHeroUp)
        let downAt = e.elapsed
        Self.run(&e, for: 10) { $0.isHeroUp }
        #expect(e.isHeroUp)
        #expect(abs(e.elapsed - downAt - Engine.heroRespawn) < 0.1)
        #expect(hypot(e.heroX - Engine.baseX, e.heroY - Engine.baseY) < Engine.homeRadius)
        #expect(e.heroHP == e.heroMaxHP)
    }

    @Test func clearingAWaveCountsIt() {
        var e = Engine(difficulty: .easy, seed: 3)
        e.skipToWave()
        e.tick(1.0 / 30)
        #expect(e.wave == 1)
        // Wave 1 on Easy is a few raiders; the Tower and Hero handle them.
        Self.run(&e, for: 120) { $0.wavesSurvived == 1 }
        #expect(e.wavesSurvived == 1)
        #expect(!e.isOver)
    }

    @Test func aWarlordComesEveryFifthWave() {
        let e = Engine(difficulty: .medium, seed: 1)
        #expect(e.roster(wave: 5).contains(.warlord))
        #expect(e.roster(wave: 10).contains(.warlord))
        #expect(!e.roster(wave: 4).contains(.warlord))
        #expect(e.roster(wave: 8).count > e.roster(wave: 2).count)
        #expect(Engine(difficulty: .hard, seed: 1).roster(wave: 6).count > Engine(difficulty: .easy, seed: 1).roster(wave: 6).count)
    }

    @Test func theHeroCantRideThroughTheBase() {
        var e = Engine(difficulty: .medium, seed: 1)
        e.setHero(x: Engine.baseX, y: Engine.baseY + 30)
        e.move(dx: 0, dy: -1)
        Self.run(&e, for: 2)
        #expect(hypot(e.heroX - Engine.baseX, e.heroY - Engine.baseY) >= Engine.baseRadius + 2)
    }

    @Test func resumesWithTheSameFuture() throws {
        var a = Engine(difficulty: .hard, seed: 9)
        a.move(dx: 0.5, dy: 0.5)
        Self.run(&a, for: 20)
        var b = try JSONDecoder().decode(Engine.self, from: JSONEncoder().encode(a))
        #expect(a == b)
        for _ in 0..<300 {
            a.tick(1.0 / 30)
            b.tick(1.0 / 30)
        }
        #expect(a == b)
    }
}

/// A simple bot: stays near the Base, fights what comes close, picks up
/// gold, and buys whatever's cheapest. Keeps the difficulties sensible.
struct BowRiderBalanceTests {
    typealias Engine = HeroDefenseEngine

    static func goTo(_ e: inout Engine, _ x: Double, _ y: Double) {
        let dx = x - e.heroX, dy = y - e.heroY
        let d = hypot(dx, dy)
        if d < 1 { e.move(dx: 0, dy: 0) } else { e.move(dx: dx / d, dy: dy / d) }
    }

    static func botRun(_ d: PuzzleDifficulty, seed: UInt64, limit: Double = 1800) -> Engine {
        var e = Engine(difficulty: d, seed: seed)
        var t = 0.0
        while t < limit, !e.isOver {
            let cheapest = e.pads.compactMap { p in e.cost(p.upgrade).map { (p, $0 - p.paid) } }.min { $0.1 < $1.1 }
            if let (pad, owed) = cheapest, e.gold >= owed {
                goTo(&e, pad.x, pad.y)
            } else if let coin = e.pickups.min(by: { hypot($0.x - e.heroX, $0.y - e.heroY) < hypot($1.x - e.heroX, $1.y - e.heroY) }),
                      hypot(coin.x - Engine.baseX, coin.y - Engine.baseY) < 60 {
                goTo(&e, coin.x, coin.y)
            } else if let foe = e.enemies.min(by: { hypot($0.x - Engine.baseX, $0.y - Engine.baseY) < hypot($1.x - Engine.baseX, $1.y - Engine.baseY) }) {
                // Keep a little distance and let the bow work.
                let a = atan2(foe.y - Engine.baseY, foe.x - Engine.baseX)
                goTo(&e, Engine.baseX + cos(a) * 20, Engine.baseY + sin(a) * 20)
            } else {
                goTo(&e, Engine.baseX, Engine.baseY + 20)
            }
            e.tick(1.0 / 20)
            t += 1.0 / 20
        }
        return e
    }

    @Test func harderDifficultiesFallSooner() {
        var waves: [PuzzleDifficulty: Int] = [:]
        for d in PuzzleDifficulty.allCases {
            waves[d] = (1...3).map { Self.botRun(d, seed: UInt64($0)).wavesSurvived }.reduce(0, +) / 3
        }
        // Hard ends around wave 8, Medium around 12, Easy around 18, and
        // each step up ends sooner.
        #expect((6...10).contains(waves[.hard]!))
        #expect((10...15).contains(waves[.medium]!))
        #expect((15...21).contains(waves[.easy]!))
        #expect(waves[.medium]! > waves[.hard]!)
        #expect(waves[.easy]! > waves[.medium]!)
    }
}

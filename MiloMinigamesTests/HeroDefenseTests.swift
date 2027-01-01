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
        var e = Engine(seed: 1)
        e.setLevel(.base, 2)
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
        var e = Engine(seed: 1)
        e.setLevel(.base, 3)
        let pad = try #require(e.pad(.frost))
        e.addGold(10)
        e.setHero(x: pad.x, y: pad.y)
        Self.run(&e, for: 2)
        #expect(e.gold == 0)
        #expect(e.pad(.frost)?.paid == 10)
        #expect(e.level(.frost) == 0)
    }

    @Test func upgradesStopAtTheTop() throws {
        var e = Engine(seed: 1)
        e.setLevel(.base, 5)
        let pad = try #require(e.pad(.hero))
        e.addGold(100_000)
        e.setHero(x: pad.x, y: pad.y)
        Self.run(&e, for: 30) { $0.cost(.hero) == nil }
        #expect(e.level(.hero) == Engine.maxLevel)
        #expect(e.cost(.hero) == nil)
    }

    @Test func aPadRestsAfterALevelBeforeTakingMore() throws {
        var e = Engine(seed: 1)
        e.setLevel(.base, 3)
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
        e.setHero(x: e.home.minX + 5, y: e.home.minY + 5)
        e.tick(1.0 / 30)
        e.setHero(x: pad.x, y: pad.y)
        e.tick(1.0 / 30)
        #expect(e.gold == gold)
        Self.run(&e, for: Engine.padRest)
        #expect(e.gold < gold)
    }

    @Test func levelsSevenToTenCostLessSteeply() throws {
        var e = Engine(seed: 1)
        e.setLevel(.base, 5)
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

    @Test func enemiesToughenFasterLater() {
        let e = Engine(seed: 1)
        #expect(e.hpScale(wave: 15) / e.hpScale(wave: 14) > e.hpScale(wave: 7) / e.hpScale(wave: 6))
        #expect(e.dpsScale(wave: 10) > e.dpsScale(wave: 1))
        #expect(e.bounty(.raider, wave: 20) > e.bounty(.raider, wave: 1))
    }

    @Test func wallsRaiseAndRepairTheBase() throws {
        var e = Engine(seed: 1)
        let before = e.baseMaxHP
        let pad = try #require(e.pad(.walls))
        e.addGold(1000)
        e.setHero(x: pad.x, y: pad.y)
        Self.run(&e, for: 3) { $0.level(.walls) == 2 }
        #expect(e.baseMaxHP > before)
        #expect(e.baseHP == e.baseMaxHP)
    }

    @Test func theHeroShootsEnemiesAndTheyDropGold() {
        var e = Engine(seed: 1)
        e.setHero(x: e.baseX - 60, y: e.baseY - 60)
        e.place(Self.enemy(.raider, x: e.baseX - 60, y: e.baseY - 30))
        Self.run(&e, for: 5) { $0.kills > 0 }
        #expect(e.kills == 1)
        #expect(e.pickups.count == 1)
        #expect(e.pickups[0].value == Engine.EnemyKind.raider.bounty)
    }

    @Test func ridingOverGoldPicksItUp() {
        var e = Engine(seed: 1)
        e.setHero(x: e.baseX - 60, y: e.baseY - 90)
        e.place(Self.enemy(.raider, x: e.baseX - 60, y: e.baseY - 60, hp: 1))
        Self.run(&e, for: 3) { !$0.pickups.isEmpty }
        e.move(dx: 0, dy: 1)
        Self.run(&e, for: 3) { $0.gold > 0 }
        #expect(e.gold == Engine.EnemyKind.raider.bounty)
        #expect(e.pickups.isEmpty)
    }

    @Test func enemiesWalkToTheBaseAndWearItDown() {
        var e = Engine(seed: 1)
        e.setHero(x: e.home.minX + 5, y: e.home.minY + 5)
        e.place(Self.enemy(.brute, x: e.baseX, y: e.baseY + 20, hp: 1e9))
        let before = e.baseHP
        Self.run(&e, for: 6)
        #expect(e.baseHP < before)
    }

    @Test func theGameEndsWhenTheBaseFalls() {
        var e = Engine(seed: 1)
        e.setHero(x: e.home.minX + 5, y: e.home.minY + 5)
        for k in 0..<6 {
            e.place(Self.enemy(.warlord, x: e.baseX + Double(k), y: e.baseY + 18, hp: 1e9, id: 2000 + k))
        }
        Self.run(&e, for: 60)
        #expect(e.isOver)
        #expect(e.baseHP == 0)
        #expect(e.score == e.wavesSurvived)
    }

    @Test func aDownedHeroComesBackAtTheBase() {
        var e = Engine(seed: 1)
        e.setHero(x: e.home.minX + 20, y: e.home.minY + 20)
        e.place(Self.enemy(.warlord, x: e.heroX + 2, y: e.heroY, hp: 1e9))
        Self.run(&e, for: 20) { !$0.isHeroUp }
        #expect(!e.isHeroUp)
        let downAt = e.elapsed
        Self.run(&e, for: 10) { $0.isHeroUp }
        #expect(e.isHeroUp)
        #expect(abs(e.elapsed - downAt - Engine.heroRespawn) < 0.1)
        #expect(hypot(e.heroX - e.baseX, e.heroY - e.baseY) < e.homeRadius)
        #expect(e.heroHP == e.heroMaxHP)
    }

    @Test func clearingAWaveCountsIt() {
        var e = Engine(seed: 3)
        e.skipToWave()
        e.tick(1.0 / 30)
        #expect(e.wave == 1)
        // Wave 1 is a few raiders; the Tower and Hero handle them.
        Self.run(&e, for: 120) { $0.wavesSurvived == 1 }
        #expect(e.wavesSurvived == 1)
        #expect(!e.isOver)
    }

    @Test func aWarlordComesEveryFifthWave() {
        let e = Engine(seed: 1)
        #expect(e.roster(wave: 5).contains(.warlord))
        #expect(e.roster(wave: 10).contains(.warlord))
        #expect(!e.roster(wave: 4).contains(.warlord))
        #expect(e.roster(wave: 8).count > e.roster(wave: 2).count)
        #expect(e.roster(wave: 6).contains(.bowman))
        #expect(!e.roster(wave: 5).contains(.bowman))
    }

    @Test func theHeroCantRideThroughTheBase() {
        var e = Engine(seed: 1)
        e.setHero(x: e.baseX, y: e.baseY + 30)
        e.move(dx: 0, dy: -1)
        Self.run(&e, for: 2)
        #expect(hypot(e.heroX - e.baseX, e.heroY - e.baseY) >= e.baseRadius + 2)
    }

    @Test func resumesWithTheSameFuture() throws {
        var a = Engine(seed: 9)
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

    // MARK: - The Base and its Lands

    @Test func theBaseOpensPlotsAndRaisesTheLevelCap() throws {
        var e = Engine(seed: 1)
        let catapult = try #require(e.pad(.catapult))
        #expect(e.price(catapult) == nil)
        #expect(e.lockedUntil(catapult) == 2)
        e.setLevel(.archers, 3)
        #expect(e.cost(.archers) == nil) // A Camp's Archers stop at level 3.
        let health = e.baseMaxHP, radius = e.baseRadius
        e.setLevel(.base, 2)
        #expect(e.cost(.catapult) != nil)
        #expect(e.cost(.archers) != nil)
        #expect(e.baseMaxHP > health)
        #expect(e.baseRadius > radius)
    }

    @Test func clearingALandOpensItAndItsEntrance() throws {
        var e = Engine(seed: 1)
        let east = try #require(e.pads.firstIndex { $0.upgrade == .land && $0.side == .east })
        let mine = try #require(e.pads.firstIndex { $0.upgrade == .mine && $0.side == .east })
        #expect(e.price(e.pads[east]) == nil) // A Camp can't clear any.
        e.setLevel(.base, 2)
        #expect(e.entrances == [.north, .south])
        #expect(!e.isShown(e.pads[mine]))
        // Closed: the Hero stops at the fog.
        e.setHero(x: e.home.maxX - 5, y: e.baseY + 40)
        e.move(dx: 1, dy: 0)
        Self.run(&e, for: 1)
        #expect(e.heroX < e.home.maxX)
        e.move(dx: 0, dy: 0)
        let raiders = e.roster(wave: 8).count
        e.addGold(1000)
        e.setHero(x: e.pads[east].x, y: e.pads[east].y)
        Self.run(&e, for: 5) { $0.isOpen(.east) }
        #expect(e.isOpen(.east))
        #expect(e.entrances == [.north, .east, .south])
        #expect(e.price(e.pads[mine]) != nil)
        #expect(e.roster(wave: 8).count > raiders)
        // One Land for each step of the Base.
        #expect(e.pads.filter { $0.upgrade == .land && $0.level == 0 }.allSatisfy { e.price($0) == nil })
        e.setHero(x: e.home.maxX - 5, y: e.baseY + 40)
        e.move(dx: 1, dy: 0)
        Self.run(&e, for: 1)
        #expect(e.heroX > e.home.maxX)
    }

    @Test func theHeroCantCutThroughTheForestCorners() {
        var e = Engine(seed: 1)
        e.setLevel(.land, 1)
        e.setHero(x: e.home.maxX + 30, y: e.home.minY + 5)
        e.move(dx: 0, dy: -1)
        Self.run(&e, for: 1)
        #expect(e.heroY >= e.home.minY)
    }

    @Test func aGoldMinePaysByItself() {
        var e = Engine(seed: 1)
        e.setLevel(.land, 1)
        e.setLevel(.mine, 1)
        Self.run(&e, for: 7)
        #expect(e.gold >= 4 * 2)
    }

    @Test func aBowmanKeepsItsDistanceAndCanBeDodged() {
        func health(dodging: Bool) -> Double {
            var e = Engine(seed: 1)
            e.setHero(x: e.baseX - 55, y: e.baseY - 70)
            e.place(Self.enemy(.bowman, x: e.heroX + 14, y: e.heroY, hp: 1e9))
            let whole = e.heroHP
            for k in 0..<180 {
                if dodging { e.move(dx: 0, dy: k / 25 % 2 == 0 ? 1 : -1) }
                e.tick(1.0 / 30)
            }
            return e.heroHP / whole
        }
        let still = health(dodging: false), moving = health(dodging: true)
        #expect(still < 1)
        #expect(moving > still)
    }

    // MARK: - Permanent upgrades

    @Test(arguments: [Engine.Variant.bowRider, .iceSurvive])
    func permanentUpgradesHelpAndCarryIntoARestart(_ v: Engine.Variant) {
        let plain = Engine(variant: v, seed: 1)
        let most = Engine(variant: v, perks: Engine.upgrades(v).reduce(into: [:]) { $0[$1.id] = 5 }, seed: 1)
        #expect(Engine.upgrades(v).count == 6)
        #expect(most.heroDamage > plain.heroDamage)
        #expect(most.heroMaxHP > plain.heroMaxHP)
        #expect(most.heroHP == most.heroMaxHP)
        #expect(most.baseMaxHP > plain.baseMaxHP)
        #expect(most.gold + most.wood > 0)
        #expect(most.restarted().heroDamage == most.heroDamage)
    }

    @Test func longerRunsPayMore() {
        var e = Engine(seed: 1)
        #expect(e.reward == 0)
        e.skipToWave()
        Self.run(&e, for: 120) { $0.wavesSurvived == 1 }
        #expect(e.reward > 0)
    }
}

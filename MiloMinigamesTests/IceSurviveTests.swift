import Foundation
import Testing
@testable import MiloMinigames

struct IceSurviveTests {
    typealias Engine = HeroDefenseEngine

    static func game(seed: UInt64 = 1, _ d: PuzzleDifficulty = .medium) -> Engine {
        Engine(variant: .iceSurvive, difficulty: d, seed: seed)
    }

    static func run(_ e: inout Engine, for limit: Double, until done: (Engine) -> Bool = { _ in false }) {
        var t = 0.0
        while t < limit, !done(e), !e.isOver {
            e.tick(1.0 / 30)
            t += 1.0 / 30
        }
    }

    static func standBy(_ tree: Engine.Tree, _ e: inout Engine) {
        e.setHero(x: tree.x + 4, y: tree.y)
    }

    @Test func treesStandAwayFromTheBase() {
        let e = Self.game()
        #expect(e.trees.count >= 20)
        #expect(e.trees.allSatisfy { hypot($0.x - Engine.baseX, $0.y - Engine.baseY) > 50 })
    }

    @Test func choppingATreeFillsTheStack() throws {
        var e = Self.game()
        let tree = try #require(e.trees.first)
        Self.standBy(tree, &e)
        Self.run(&e, for: 10) { $0.carriedWood == 3 }
        #expect(e.carriedWood == 3)
        #expect(e.wood == 0)
    }

    @Test func theStackOnlyHoldsSoMuch() {
        var e = Self.game()
        // Two trees' worth wouldn't fit on a 10-high Stack.
        let near = e.trees.sorted { hypot($0.x - e.trees[0].x, $0.y - e.trees[0].y) < hypot($1.x - e.trees[0].x, $1.y - e.trees[0].y) }
        Self.standBy(near[0], &e)
        Self.run(&e, for: 15)
        Self.standBy(near[1], &e)
        Self.run(&e, for: 15)
        #expect(e.carried <= e.stackSize)
        #expect(e.stackSize == 10)
    }

    @Test func aFelledTreeGrowsBack() throws {
        var e = Self.game()
        let tree = try #require(e.trees.first)
        Self.standBy(tree, &e)
        Self.run(&e, for: 10) { $0.trees[0].wood == 0 }
        #expect(e.trees[0].wood == 0)
        #expect(e.carriedWood == Engine.treeWood)
        e.setHero(x: Engine.baseX, y: Engine.baseY + 18)
        Self.run(&e, for: Engine.treeRegrow + 1)
        #expect(e.trees[0].wood == Engine.treeWood)
    }

    @Test func walkingHomeBanksTheStack() throws {
        var e = Self.game()
        let tree = try #require(e.trees.first)
        Self.standBy(tree, &e)
        Self.run(&e, for: 10) { $0.carriedWood == 4 }
        e.setHero(x: Engine.baseX, y: Engine.baseY + 18)
        e.tick(1.0 / 30)
        #expect(e.wood == 4)
        #expect(e.carried == 0)
    }

    @Test func animalsDropMeatThatRidesOnTheStack() {
        var e = Self.game()
        e.setHero(x: 30, y: 30)
        e.place(Engine.Enemy(id: 900, kind: .wolf, x: 33, y: 30, hp: 1, maxHP: 1))
        Self.run(&e, for: 3) { $0.carriedMeat > 0 }
        #expect(e.carriedMeat == Engine.EnemyKind.wolf.bounty)
        #expect(e.meat == 0)
    }

    @Test func woodAndMeatBuyDifferentThings() throws {
        let e = Self.game()
        #expect(e.price(try #require(e.pad(.tower)))?.resource == .wood)
        #expect(e.price(try #require(e.pad(.base)))?.resource == .wood)
        #expect(e.price(try #require(e.pad(.barricade)))?.resource == .wood)
        #expect(e.price(try #require(e.pad(.post)))?.resource == .meat)
        #expect(e.price(try #require(e.pad(.hero)))?.resource == .meat)
        #expect(e.price(try #require(e.pad(.repair)))?.resource == .meat)
    }

    @Test func upgradingTheBaseGrowsTheStackAndUnlocksSpots() throws {
        var e = Self.game()
        let locked = e.pads.filter { $0.unlockAt == 2 }
        #expect(!locked.isEmpty)
        #expect(locked.allSatisfy { e.price($0) == nil })
        let pad = try #require(e.pad(.base))
        e.add(.wood, 500)
        e.setHero(x: pad.x, y: pad.y)
        Self.run(&e, for: 5) { $0.level(.base) == 2 }
        #expect(e.stackSize == 15)
        #expect(e.baseHP == e.baseMaxHP)
        #expect(e.pads.filter { $0.unlockAt == 2 }.allSatisfy { e.price($0) != nil })
    }

    @Test func aBarricadeHoldsEnemiesOff() throws {
        var e = Self.game()
        let i = try #require(e.pads.firstIndex { $0.upgrade == .barricade && $0.unlockAt == 1 })
        e.add(.wood, 100)
        e.setHero(x: e.pads[i].x, y: e.pads[i].y)
        Self.run(&e, for: 3) { $0.pads[i].level == 1 }
        #expect(e.pads[i].hp == e.barricadeMaxHP(1))
        e.setHero(x: 5, y: 5)
        // A bear right outside the wall stops to break it before the Base.
        let p = e.pads[i]
        let a = atan2(p.y - Engine.baseY, p.x - Engine.baseX)
        e.place(Engine.Enemy(id: 901, kind: .bear, x: p.x + cos(a) * 8, y: p.y + sin(a) * 8, hp: 1e9, maxHP: 1e9))
        let base = e.baseHP
        Self.run(&e, for: 4)
        #expect(e.pads[i].hp < e.barricadeMaxHP(1))
        #expect(e.baseHP == base)
    }

    @Test func aSpearPostThrowsAtEnemies() throws {
        var e = Self.game()
        let i = try #require(e.pads.firstIndex { $0.upgrade == .post && $0.unlockAt == 1 })
        e.add(.meat, 100)
        e.setHero(x: e.pads[i].x, y: e.pads[i].y)
        Self.run(&e, for: 3) { $0.pads[i].level == 1 }
        e.setHero(x: 5, y: 5)
        let p = e.pads[i]
        e.place(Engine.Enemy(id: 902, kind: .wolf, x: p.x + 20, y: p.y, hp: 6, maxHP: 6))
        Self.run(&e, for: 6) { $0.kills > 0 }
        #expect(e.kills == 1)
    }

    @Test func repairsMendTheBaseForMeat() throws {
        var e = Self.game()
        e.damageBase(100)
        let before = e.baseHP
        let pad = try #require(e.pad(.repair))
        e.add(.meat, 6)
        e.setHero(x: pad.x, y: pad.y)
        Self.run(&e, for: 2) { $0.meat == 0 }
        #expect(e.baseHP > before)
        // Nothing to mend: no meat spent.
        e.add(.meat, 100)
        Self.run(&e, for: 10) { $0.baseHP == $0.baseMaxHP }
        let left = e.meat
        Self.run(&e, for: 2)
        #expect(e.meat == left)
    }

    @Test func eachRepairCostsMoreThanTheLast() throws {
        var e = Self.game()
        let pad = try #require(e.pad(.repair))
        #expect(e.price(pad)?.amount == 6)
        e.add(.meat, 200)
        e.setHero(x: pad.x, y: pad.y)
        for n in 1...3 {
            // Down to 30% health, then stand on the Pad until it's mended once more.
            e.damageBase(e.baseHP - e.baseMaxHP * 0.3)
            let before = e.baseHP
            Self.run(&e, for: 3) { $0.repairs == n }
            #expect(e.repairs == n)
            #expect(e.baseHP - before > e.baseMaxHP * 0.3)
            #expect(e.price(try #require(e.pad(.repair)))?.amount == 6 + 3 * n)
        }
    }

    @Test func theBaseStopsAtSixWhileOtherPadsGoToTen() throws {
        var e = Self.game()
        let pad = try #require(e.pad(.base))
        e.add(.wood, 100_000)
        e.setHero(x: pad.x, y: pad.y)
        Self.run(&e, for: 20) { $0.cost(.base) == nil }
        #expect(e.level(.base) == Engine.baseMaxLevel)
        let tower = try #require(e.pad(.tower))
        e.setHero(x: tower.x, y: tower.y)
        Self.run(&e, for: 30) { $0.cost(.tower) == nil }
        #expect(e.level(.tower) == Engine.maxLevel)
    }

    @Test func daysHaveAFewWolvesAndNightsBringTheWave() {
        var e = Self.game()
        e.setHero(x: Engine.baseX, y: Engine.baseY + 18)
        Self.run(&e, for: 50)
        #expect(!e.isNight)
        #expect(e.enemies.allSatisfy { !$0.inWave })
        #expect(e.enemies.count <= 6)
        Self.run(&e, for: 15) { $0.isNight }
        #expect(e.isNight)
        #expect(e.wave == 1)
    }

    @Test func dayWanderersDontHoldUpTheNextNight() {
        var e = Self.game()
        e.setHero(x: 5, y: 5)
        e.place(Engine.Enemy(id: 903, kind: .wolf, x: 150, y: 230, hp: 1e9, maxHP: 1e9, inWave: false))
        #expect(e.isBetweenWaves)
        let before = e.nextWaveIn
        Self.run(&e, for: 2)
        #expect(e.nextWaveIn < before - 1.9)
    }

    @Test func aDownedHeroLosesWhatItCarried() throws {
        var e = Self.game()
        let tree = try #require(e.trees.first)
        Self.standBy(tree, &e)
        Self.run(&e, for: 10) { $0.carriedWood >= 3 }
        e.place(Engine.Enemy(id: 904, kind: .greatBear, x: e.heroX + 3, y: e.heroY, hp: 1e9, maxHP: 1e9))
        Self.run(&e, for: 30) { !$0.isHeroUp }
        #expect(!e.isHeroUp)
        #expect(e.carried == 0)
    }

    @Test func theGreatBearComesEveryFifthNight() {
        let e = Self.game()
        #expect(e.roster(wave: 5).contains(.greatBear))
        #expect(!e.roster(wave: 4).contains(.greatBear))
        #expect(e.roster(wave: 1).allSatisfy { $0 == .wolf })
        #expect(e.roster(wave: 3).contains(.bear))
    }

    @Test func resumesWithTheSameFuture() throws {
        var a = Self.game(seed: 5, .hard)
        a.move(dx: 0.3, dy: 0.8)
        Self.run(&a, for: 70)
        var b = try JSONDecoder().decode(Engine.self, from: JSONEncoder().encode(a))
        #expect(a == b)
        for _ in 0..<300 {
            a.tick(1.0 / 30)
            b.tick(1.0 / 30)
        }
        #expect(a == b)
    }
}

/// A simple bot: by day it chops, banks and spends on the cheapest thing it
/// can afford; by night it stays near the Base and fights.
struct IceSurviveBalanceTests {
    typealias Engine = HeroDefenseEngine

    static func goTo(_ e: inout Engine, _ x: Double, _ y: Double) {
        let dx = x - e.heroX, dy = y - e.heroY
        let d = hypot(dx, dy)
        if d < 1 { e.move(dx: 0, dy: 0) } else { e.move(dx: dx / d, dy: dy / d) }
    }

    static func dist(_ e: Engine, _ x: Double, _ y: Double) -> Double { hypot(x - e.heroX, y - e.heroY) }

    static func botRun(_ d: PuzzleDifficulty, seed: UInt64, limit: Double = 2400) -> Engine {
        var e = Engine(variant: .iceSurvive, difficulty: d, seed: seed)
        var t = 0.0
        var heading: Int?
        while t < limit, !e.isOver {
            let affordable = e.pads.compactMap { p -> (Engine.Pad, Int)? in
                guard let price = e.price(p), p.upgrade != .repair || e.needsRepair else { return nil }
                let owed = price.amount - p.paid
                return e.banked(price.resource) >= owed ? (p, owed) : nil
            }.min { $0.1 < $1.1 }
            let foe = e.enemies.min { dist(e, $0.x, $0.y) < dist(e, $1.x, $1.y) }
            if let foe, dist(e, foe.x, foe.y) < 12 {
                goTo(&e, foe.x, foe.y)
            } else if let (pad, _) = affordable {
                goTo(&e, pad.x, pad.y)
            } else if e.isNight {
                if let meat = e.pickups.min(by: { dist(e, $0.x, $0.y) < dist(e, $1.x, $1.y) }),
                   hypot(meat.x - Engine.baseX, meat.y - Engine.baseY) < 45, e.carried < e.stackSize {
                    goTo(&e, meat.x, meat.y)
                } else if let near = e.enemies.min(by: { hypot($0.x - Engine.baseX, $0.y - Engine.baseY) < hypot($1.x - Engine.baseX, $1.y - Engine.baseY) }) {
                    goTo(&e, near.x, near.y)
                } else {
                    goTo(&e, Engine.baseX, Engine.baseY + 18)
                }
            } else if e.carried >= e.stackSize || (e.nextWaveIn < 8 && e.carried > 0) {
                goTo(&e, Engine.baseX, Engine.baseY + 15)
            } else if let meat = e.pickups.min(by: { dist(e, $0.x, $0.y) < dist(e, $1.x, $1.y) }), dist(e, meat.x, meat.y) < 40 {
                goTo(&e, meat.x, meat.y)
            } else {
                if heading == nil || e.trees[heading!].wood == 0 {
                    heading = e.trees.indices.filter { e.trees[$0].wood > 0 }
                        .min { dist(e, e.trees[$0].x, e.trees[$0].y) < dist(e, e.trees[$1].x, e.trees[$1].y) }
                }
                if let h = heading {
                    let tree = e.trees[h]
                    if dist(e, tree.x, tree.y) > 4.5 { goTo(&e, tree.x, tree.y) } else { e.move(dx: 0, dy: 0) }
                }
            }
            e.tick(1.0 / 20)
            t += 1.0 / 20
        }
        return e
    }

    @Test func harderDifficultiesFallSooner() {
        var nights: [PuzzleDifficulty: Int] = [:]
        for d in PuzzleDifficulty.allCases {
            nights[d] = (1...3).map { Self.botRun(d, seed: UInt64($0)).wavesSurvived }.reduce(0, +) / 3
        }
        // Hard ends around night 9, Medium around 13, Easy around 18, and
        // each step up ends sooner.
        #expect((7...11).contains(nights[.hard]!))
        #expect((11...16).contains(nights[.medium]!))
        #expect((15...21).contains(nights[.easy]!))
        #expect(nights[.medium]! > nights[.hard]!)
        #expect(nights[.easy]! > nights[.medium]!)
    }
}

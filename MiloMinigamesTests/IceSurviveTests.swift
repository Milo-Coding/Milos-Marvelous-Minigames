import Foundation
import Testing
@testable import MiloMinigames

struct IceSurviveTests {
    typealias Engine = HeroDefenseEngine

    static func game(seed: UInt64 = 1) -> Engine {
        Engine(variant: .iceSurvive, seed: seed)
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
        #expect(e.trees.allSatisfy { hypot($0.x - e.baseX, $0.y - e.baseY) > 50 })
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
        e.setHero(x: e.baseX, y: e.baseY + 18)
        Self.run(&e, for: Engine.treeRegrow + 1)
        #expect(e.trees[0].wood == Engine.treeWood)
    }

    @Test func walkingHomeBanksTheStack() throws {
        var e = Self.game()
        let tree = try #require(e.trees.first)
        Self.standBy(tree, &e)
        Self.run(&e, for: 10) { $0.carriedWood == 4 }
        e.setHero(x: e.baseX, y: e.baseY + 18)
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
        #expect(e.price(try #require(e.pad(.sawmill)))?.resource == .wood)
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
        let a = atan2(p.y - e.baseY, p.x - e.baseX)
        e.place(Engine.Enemy(id: 901, kind: .bear, x: p.x + cos(a) * 8, y: p.y + sin(a) * 8, hp: 1e9, maxHP: 1e9))
        let base = e.baseHP
        Self.run(&e, for: 4)
        #expect(e.pads[i].hp < e.barricadeMaxHP(1))
        #expect(e.baseHP == base)
    }

    @Test func aWatchtowerNeedsItsSurvivorAndTheWarmth() throws {
        func kills(_ change: (inout Engine) -> Void) -> Int {
            var e = Self.game()
            change(&e)
            e.setHero(x: 5, y: 5)
            let p = e.pads[e.pads.firstIndex { $0.upgrade == .tower && $0.level == 1 }!]
            e.place(Engine.Enemy(id: 902, kind: .wolf, x: p.x + 20, y: p.y, hp: 6, maxHP: 6))
            Self.run(&e, for: 4)
            return e.kills
        }
        #expect(kills { _ in } == 1)
        #expect(kills { $0.stripSurvivors() } == 0)
    }

    @Test func survivorsFollowTheHeroHomeAndGoToWork() throws {
        var e = Self.game()
        e.setLevel(.sawmill, 1)
        let lost = try #require(e.survivors.first { $0.state == .lost })
        #expect(!e.isWarm(lost.x, lost.y))
        e.setHero(x: lost.x + 3, y: lost.y)
        Self.run(&e, for: 1)
        #expect(e.survivors.first { $0.id == lost.id }?.state == .following)
        e.setHero(x: e.baseX, y: e.baseY + 16)
        Self.run(&e, for: 10) { g in g.survivors.allSatisfy { $0.state != .following } }
        #expect(e.population == 2)
        let mill = try #require(e.pads.firstIndex { $0.upgrade == .sawmill })
        #expect(e.isWorking(mill))
        let wood = e.wood
        Self.run(&e, for: 12)
        #expect(e.wood > wood)
    }

    @Test func aFullHomeTakesNobodyUntilThereIsAShelter() throws {
        var e = Self.game()
        #expect(e.room == 2)
        e.setLevel(.shelter, 1)
        #expect(e.room == 4)
    }

    @Test func theFireBurnsWoodAtNightAndShrinksWithoutIt() {
        var e = Self.game()
        let warmth = e.warmth
        e.setHero(x: e.baseX, y: e.baseY + 16)
        e.add(.wood, 3)
        e.skipToWave()
        var wentOut = false
        for _ in 0..<(40 * 30) where !e.isOver {
            if e.tick(1.0 / 30).contains(.fireOut) { wentOut = true }
            if e.isOver || !e.isNight { break }
        }
        #expect(e.wood == 0)
        #expect(wentOut || !e.isNight)
        #expect(e.warmth < warmth)
        e.add(.wood, 200)
        Self.run(&e, for: 8)
        #expect(e.warmth == warmth)
    }

    @Test func upgradingTheFurnaceWidensTheWarmth() {
        var e = Self.game()
        var last = e.warmth
        for level in 2...6 {
            e.setLevel(.base, level)
            #expect(e.warmth > last)
            last = e.warmth
        }
        // At its widest, every Plot is warm.
        #expect(e.pads.allSatisfy { e.isWarm($0.x, $0.y) })
    }

    @Test func aDarkNightOutsideHurtsButNeverKills() {
        var e = Self.game()
        e.skipToWave()
        e.tick(1.0 / 30)
        e.setHero(x: 4, y: 4)
        let before = e.heroHP
        e.tick(1.0)
        #expect(e.heroHP < before)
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
        e.setLevel(.base, 6)
        #expect(e.cost(.base) == nil)
        e.setLevel(.tower, 9)
        #expect(e.cost(.tower) != nil)
        e.setLevel(.tower, Engine.maxLevel)
        #expect(e.cost(.tower) == nil)
    }

    @Test func daysHaveAFewWolvesAndNightsBringTheWave() {
        var e = Self.game()
        e.setHero(x: e.baseX, y: e.baseY + 18)
        Self.run(&e, for: 45)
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
        var a = Self.game(seed: 5)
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

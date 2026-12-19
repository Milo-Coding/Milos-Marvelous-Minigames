import Foundation
import Testing
@testable import MiloMinigames

struct RollingFortTests {
    typealias Engine = RollingFortEngine

    private func run(_ e: inout Engine, seconds: Double) -> [Engine.Event] {
        var events: [Engine.Event] = []
        var t = 0.0
        while t < seconds, !e.isOver {
            events += e.tick(0.05)
            t += 0.05
        }
        return events
    }

    /// Buys a Floor with `weapon`, re-rolling the offer by selling until it comes up.
    private func addFloor(_ e: inout Engine, _ weapon: Engine.Weapon) {
        e.grant(coins: 1_000)
        while true {
            e.buyFloor()
            guard let offer = e.offer else { return }
            if offer.contains(weapon) { e.choose(weapon); return }
            e.choose(offer[0])
            e.sell(floor: e.floors.last!.id)
        }
    }

    @Test func rollsOnWhenTheRoadIsClear() {
        var e = Engine(difficulty: .easy, seed: 1)
        _ = e.tick(1)
        #expect(e.meters > 4.9 && e.meters < 5.1)
        #expect(e.isRolling)
    }

    @Test func aWalkerAtTheCartStopsTheFortAndBitesTheCart() {
        var e = Engine(difficulty: .easy, seed: 1)
        e.place(.walker, x: Engine.fortRight + 3.5, hp: 10_000)
        let hp = e.cart.hp
        _ = e.tick(2)
        #expect(!e.isRolling)
        #expect(e.cart.hp < hp)
        #expect(e.meters < 0.5)
    }

    @Test func aFlyerBitesTheTopFloor() {
        var e = Engine(difficulty: .easy, seed: 1)
        e.buyFloor()
        e.choose(e.offer![0])
        e.place(.flyer, x: Engine.fortRight + 4, y: Engine.floorMidY(1), hp: 10_000)
        let cart = e.cart.hp, top = e.floors[1].hp
        _ = e.tick(2)
        #expect(e.floors[1].hp < top)
        #expect(e.cart.hp == cart)
    }

    @Test func buyingAFloorWaitsForAWeaponChoice() {
        var e = Engine(difficulty: .easy, seed: 3)
        #expect(e.coins == 80)
        e.buyFloor()
        #expect(e.coins == 30)
        #expect(e.offer?.count == 3)
        #expect(e.tick(1).isEmpty)
        #expect(e.meters == 0)
        let pick = e.offer![1]
        e.choose(pick)
        #expect(e.offer == nil)
        #expect(e.floors.map(\.weapon) == [nil, pick])
    }

    @Test func pricesRiseAndCapAtFiveFloors() {
        var e = Engine(difficulty: .easy, seed: 1)
        e.grant(coins: 10_000)
        for price in Engine.floorPrices {
            #expect(e.nextFloorPrice == price)
            e.buyFloor()
            e.choose(e.offer![0])
        }
        #expect(e.floorCount == 5)
        #expect(!e.canBuyFloor)
    }

    @Test func upgradingAddsHealthAndSellingRefundsHalf() {
        var e = Engine(difficulty: .easy, seed: 1)
        e.grant(coins: 1_000)
        e.buyFloor()
        e.choose(e.offer![0])
        let id = e.floors[1].id
        let hp = e.floors[1].hp
        let price = e.upgradePrice(floor: id)!
        e.upgrade(floor: id)
        #expect(e.floors[1].level == 2)
        #expect(e.floors[1].hp > hp)
        #expect(e.sellValue(floor: id) == (50 + price) / 2)
        let coins = e.coins
        e.sell(floor: id)
        #expect(e.floorCount == 0)
        #expect(e.coins == coins + (50 + price) / 2)
        #expect(e.sellValue(floor: 0) == nil)
    }

    @Test func levelsStopAtTen() {
        var e = Engine(difficulty: .easy, seed: 1)
        e.grant(coins: 100_000)
        for _ in 0..<20 { e.upgrade(floor: 0); e.upgradeHero(); e.upgradeEnergy() }
        #expect(e.cart.level == Engine.maxLevel)
        #expect(e.heroLevel == Engine.maxLevel)
        #expect(e.energyRate == 2.0)
    }

    @Test func aFallenFloorDropsTheOnesAbove() {
        var e = Engine(difficulty: .easy, seed: 1)
        e.grant(coins: 1_000)
        addFloor(&e, .rifle)
        addFloor(&e, .cannon)
        addFloor(&e, .rocket)
        // Nobody upstairs can be reached by walkers; only a flyer hurts the top.
        e.place(.flyer, x: Engine.fortRight + 4, y: Engine.floorMidY(3), hp: 100_000)
        var events: [Engine.Event] = []
        for _ in 0..<800 where e.floors.count == 4 { events += e.tick(0.05) }
        #expect(events.contains(.floorLost(3)))
        #expect(e.floors.count < 4)
        #expect(!e.isOver)
    }

    @Test func weaponsAndTheHeroKillAndPay() {
        var e = Engine(difficulty: .easy, seed: 1)
        addFloor(&e, .rifle)
        e.place(.walker, x: 60)
        let coins = e.coins
        let events = run(&e, seconds: 5)
        #expect(events.contains { if case .killed(.walker, _, _, _) = $0 { true } else { false } })
        #expect(e.coins > coins)
        #expect(e.kills >= 1)
    }

    @Test func blastAndRepairCostEnergy() {
        var e = Engine(difficulty: .easy, seed: 1)
        e.place(.walker, x: 80, hp: 1)
        #expect(!e.canBlast)
        e.grant(energy: 60)
        #expect(e.blast().contains(.blast))
        #expect(e.zombies.isEmpty)
        #expect(e.energy == 30)
        e.place(.walker, x: Engine.fortRight + 3.5, hp: 10_000)
        _ = e.tick(3)
        #expect(e.canRepair)
        let hp = e.cart.hp
        #expect(e.repair() == [.repaired])
        #expect(e.cart.hp > hp)
        #expect(e.energy < 12)
    }

    @Test func aBruteComesEvery250Meters() {
        var e = Engine(difficulty: .easy, seed: 9)
        e.grant(coins: 100_000)
        for _ in 0..<5 { e.buyFloor(); e.choose(e.offer!.contains(.cannon) ? .cannon : e.offer![0]) }
        for f in e.floors { for _ in 0..<9 { e.upgrade(floor: f.id) } }
        let events = run(&e, seconds: 120)
        #expect(e.meters >= 250)
        #expect(events.contains(.bruteComing))
    }

    @Test func harderIsTougher() {
        let easy = Engine(difficulty: .easy, seed: 1), hard = Engine(difficulty: .hard, seed: 1)
        #expect(hard.toughness(at: 0) > easy.toughness(at: 0))
        #expect(hard.toughness(at: 1000) / hard.toughness(at: 0) > easy.toughness(at: 1000) / easy.toughness(at: 0))
        #expect(easy.toughness(at: 1000) > easy.toughness(at: 500))
    }

    /// A simple player: buy and upgrade whenever affordable, Repair when hurt.
    @Test(arguments: PuzzleDifficulty.allCases)
    func aSensiblePlayerGetsSomewhereButNotForever(_ d: PuzzleDifficulty) {
        var e = Engine(difficulty: d, seed: 42)
        var t = 0.0
        while !e.isOver, t < 1800 {
            if e.canBuyFloor { e.buyFloor() }
            if let offer = e.offer { e.choose(offer.contains(.cannon) && e.floorCount < 2 ? .cannon : offer.contains(.rocket) ? .rocket : offer[0]) }
            if let weakest = e.floors.min(by: { $0.level < $1.level }), e.canUpgrade(floor: weakest.id) { e.upgrade(floor: weakest.id) }
            if e.canUpgradeHero && e.heroLevel < e.cart.level { e.upgradeHero() }
            if e.canUpgradeEnergy { e.upgradeEnergy() }
            if e.cart.hp < e.cart.maxHP * 0.5 { _ = e.repair() }
            if e.energy >= 55 { _ = e.blast() }
            _ = e.tick(0.1)
            t += 0.1
        }
        print("Rolling Fort \(d): \(e.score) m, \(e.kills) kills, \(e.floorCount) floors, \(Int(t)) s")
        #expect(e.score > 300)
        #expect(e.isOver)
    }

    @Test func survivesASaveRoundTrip() throws {
        var e = Engine(difficulty: .medium, seed: 5)
        e.buyFloor()
        _ = e.tick(1)
        let data = try JSONEncoder().encode(e)
        #expect(try JSONDecoder().decode(Engine.self, from: data) == e)
    }
}

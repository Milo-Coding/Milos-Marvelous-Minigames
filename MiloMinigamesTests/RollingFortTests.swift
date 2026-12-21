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

    /// Buys a Floor with `weapon`, starting it over until the offer has it.
    private func addFloor(_ e: inout Engine, _ weapon: Engine.Weapon) {
        while true {
            e.grant(coins: 1_000)
            e.buyFloor()
            let id = e.floors.last!.id
            e.buyWeapon(floor: id)
            if e.offer!.contains(weapon) { e.choose(weapon); return }
            e.choose(e.offer![0])
            e.sell(floor: id)
        }
    }

    /// Bare Floors that can't shoot.
    private func withFloors(_ n: Int) -> Engine {
        var e = Engine(difficulty: .easy, seed: 1)
        e.grant(coins: 10_000)
        for _ in 0..<n { e.buyFloor() }
        return e
    }

    @Test func rollsOnWhenTheRoadIsClear() {
        var e = Engine(difficulty: .easy, seed: 1)
        _ = e.tick(1)
        #expect(e.meters > 4.9 && e.meters < 5.1)
        #expect(e.isRolling)
    }

    @Test func aWalkerStopsTheFortAndHitsOnlyTheBottomFloor() {
        var e = withFloors(3)
        e.place(.walker, x: Engine.fortRight + 3.5, hp: 10_000)
        let full = e.floors[0].maxHP
        _ = e.tick(2)
        #expect(!e.isRolling)
        #expect(e.floors[0].hp < full)
        #expect(e.floors[1].hp == full && e.floors[2].hp == full)
        #expect(e.heroHP == e.heroMaxHP)
        #expect(e.meters < 0.5)
    }

    @Test func aBruteHitsTheBottomTwoFloors() {
        var e = withFloors(3)
        e.place(.brute, x: Engine.fortRight + 7, hp: 10_000)
        let full = e.floors[0].maxHP
        _ = e.tick(1)
        #expect(e.floors[0].hp < full)
        #expect(e.floors[1].hp == e.floors[0].hp)
        #expect(e.floors[2].hp == full)
        #expect(e.heroHP == e.heroMaxHP)
    }

    @Test func aBruteReachesTheHeroOnASingleFloor() {
        var e = withFloors(1)
        e.place(.brute, x: Engine.fortRight + 7, hp: 10_000)
        _ = e.tick(1)
        #expect(e.floors[0].hp < e.floors[0].maxHP)
        #expect(e.heroHP < e.heroMaxHP)
    }

    @Test func aFlyerSkipsTheFloorsAndHitsTheHero() {
        var e = withFloors(2)
        e.place(.flyer, x: Engine.fortRight + 4, y: e.heroMidY, hp: 10_000)
        _ = e.tick(3)
        #expect(e.heroHP < e.heroMaxHP)
        #expect(e.floors.allSatisfy { $0.hp == $0.maxHP })
    }

    @Test func theRunEndsWhenTheHeroFallsEvenWithFloorsLeft() {
        var e = withFloors(3)
        for _ in 0..<5 { e.place(.flyer, x: Engine.fortRight, y: e.heroMidY, hp: 100_000) }
        _ = run(&e, seconds: 30)
        #expect(e.isOver)
        #expect(e.heroHP <= 0)
        #expect(e.floorCount == 3)
    }

    @Test func walkersReachTheHeroOnceTheFloorsAreGone() {
        var e = withFloors(1)
        for _ in 0..<4 { e.place(.walker, x: Engine.fortRight + 3.5, hp: 100_000) }
        for _ in 0..<800 where e.floorCount == 1 { _ = e.tick(0.05) }
        #expect(e.floorCount == 0)
        #expect(!e.isOver)
        #expect(e.heroHP == e.heroMaxHP)
        _ = run(&e, seconds: 60)
        #expect(e.isOver)
    }

    @Test func aFloorAndItsWeaponAreBoughtSeparately() {
        var e = Engine(difficulty: .easy, seed: 3)
        #expect(e.coins == 80)
        e.buyFloor()
        #expect(e.coins == 50)
        #expect(e.offer == nil)
        #expect(e.floors.map(\.weapon) == [nil])
        _ = e.tick(1)
        #expect(e.meters > 0)
        let id = e.floors[0].id, meters = e.meters
        e.buyWeapon(floor: id)
        #expect(e.coins == 20)
        #expect(e.offer?.count == 3)
        #expect(e.tick(1).isEmpty)
        #expect(e.meters == meters)
        let pick = e.offer![1]
        e.choose(pick)
        #expect(e.offer == nil)
        #expect(e.floors.map(\.weapon) == [pick])
        #expect(e.weaponPrice(floor: id) == nil)
    }

    @Test func pricesRiseAndCapAtFiveFloors() {
        var e = Engine(difficulty: .easy, seed: 1)
        e.grant(coins: 10_000)
        for price in Engine.floorPrices {
            #expect(e.nextFloorPrice == price)
            e.buyFloor()
        }
        #expect(e.floorCount == 5)
        #expect(!e.canBuyFloor)
        for (f, price) in zip(e.floors, Engine.weaponPrices) {
            #expect(e.weaponPrice(floor: f.id) == price)
            e.buyWeapon(floor: f.id)
            e.choose(e.offer![0])
        }
    }

    @Test func upgradingAddsHealthAndSellingRefundsHalf() {
        var e = Engine(difficulty: .easy, seed: 1)
        e.grant(coins: 1_000)
        e.buyFloor()
        let id = e.floors[0].id
        e.buyWeapon(floor: id)
        e.choose(e.offer![0])
        let hp = e.floors[0].hp
        let price = e.upgradePrice(floor: id)!
        e.upgrade(floor: id)
        #expect(e.floors[0].level == 2)
        #expect(e.floors[0].hp > hp)
        #expect(e.sellValue(floor: id) == (60 + price) / 2)
        let coins = e.coins
        e.sell(floor: id)
        #expect(e.floorCount == 0)
        #expect(e.coins == coins + (60 + price) / 2)
    }

    @Test func levelsStopAtTen() {
        var e = Engine(difficulty: .easy, seed: 1)
        e.grant(coins: 100_000)
        e.buyFloor()
        for _ in 0..<20 { e.upgrade(floor: e.floors[0].id); e.upgradeHero(); e.upgradeEnergy() }
        #expect(e.floors[0].level == Engine.maxLevel)
        #expect(e.heroHP == Engine.heroMaxHP(level: Engine.maxLevel))
        #expect(e.heroLevel == Engine.maxLevel)
        #expect(e.energyRate == 2.0)
    }

    @Test func aFallenFloorDropsTheOnesAbove() {
        var e = withFloors(3)
        let ids = e.floors.map(\.id), feet = e.heroFeetY
        for _ in 0..<3 { e.place(.walker, x: Engine.fortRight + 3.5, hp: 100_000) }
        var events: [Engine.Event] = []
        for _ in 0..<800 where e.floorCount == 3 { events += e.tick(0.05) }
        #expect(events.contains(.floorLost(0)))
        #expect(e.floors.map(\.id) == Array(ids.dropFirst()))
        #expect(e.heroFeetY == feet + Engine.floorHeight)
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
        let hp = e.heroHP
        #expect(e.repair() == [.repaired])
        #expect(e.heroHP > hp)
        #expect(e.energy < 12)
    }

    @Test func aBruteComesEvery250Meters() {
        var e = Engine(difficulty: .easy, seed: 9)
        e.grant(coins: 100_000)
        for _ in 0..<5 {
            e.buyFloor()
            e.buyWeapon(floor: e.floors.last!.id)
            e.choose(e.offer!.contains(.cannon) ? .cannon : e.offer![0])
        }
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
            if let bare = e.floors.first(where: { $0.weapon == nil }) { e.buyWeapon(floor: bare.id) } else { e.buyFloor() }
            if let offer = e.offer { e.choose(offer.contains(.cannon) && e.floorCount < 3 ? .cannon : offer.contains(.rocket) ? .rocket : offer[0]) }
            if let weakest = e.floors.min(by: { $0.level < $1.level }), e.canUpgrade(floor: weakest.id) { e.upgrade(floor: weakest.id) }
            if e.canUpgradeHero && e.heroLevel <= (e.floors.map(\.level).min() ?? 1) { e.upgradeHero() }
            if e.canUpgradeEnergy { e.upgradeEnergy() }
            if e.heroHP < e.heroMaxHP * 0.6 || e.floors.first.map({ $0.hp < $0.maxHP * 0.5 }) ?? false { _ = e.repair() }
            if e.energy >= 55 { _ = e.blast() }
            _ = e.tick(0.1)
            t += 0.1
        }
        print("Rolling Fort \(d): \(e.score) m, \(e.kills) kills, \(e.floorCount) floors, \(Int(t)) s")
        #expect(e.score > 250)
        #expect(e.isOver)
    }

    @Test func survivesASaveRoundTrip() throws {
        var e = Engine(difficulty: .medium, seed: 5)
        e.buyFloor()
        _ = e.tick(1)
        e.buyWeapon(floor: e.floors[0].id)
        let data = try JSONEncoder().encode(e)
        #expect(try JSONDecoder().decode(Engine.self, from: data) == e)
    }
}

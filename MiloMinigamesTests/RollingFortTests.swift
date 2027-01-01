import Foundation
import Testing
@testable import MiloMinigames

struct RollingFortTests {
    typealias Engine = RollingFortEngine

    private func run(_ e: inout Engine, seconds: Double) -> [Engine.Event] {
        var events: [Engine.Event] = []
        var t = 0.0
        while t < seconds, !e.isFinished {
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
        var e = Engine(seed: 1)
        e.grant(coins: 10_000)
        for _ in 0..<n { e.buyFloor() }
        return e
    }

    @Test func rollsOnWhenTheRoadIsClear() {
        var e = Engine(seed: 1)
        _ = e.tick(1)
        #expect(e.meters > 4.9 && e.meters < 5.1)
        #expect(e.isRolling)
    }

    @Test func aWalkerStopsTheFortAndHitsOnlyTheBottomFloor() {
        var e = withFloors(3)
        e.place(.walker, x: Engine.fortRight + 3.5, hp: 10_000)
        let full = e.maxHP(e.floors[0])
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
        let full = e.maxHP(e.floors[0])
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
        #expect(e.floors[0].hp < e.maxHP(e.floors[0]))
        #expect(e.heroHP < e.heroMaxHP)
    }

    @Test func aFlyerSkipsTheFloorsAndHitsTheHero() {
        var e = withFloors(2)
        e.place(.flyer, x: Engine.fortRight + 4, y: e.heroMidY, hp: 10_000)
        _ = e.tick(3)
        #expect(e.heroHP < e.heroMaxHP)
        #expect(e.floors.map(\.hp) == e.floors.map(e.maxHP))
    }

    @Test func theRunEndsWhenTheHeroFallsEvenWithFloorsLeft() {
        var e = withFloors(3)
        for _ in 0..<5 { e.place(.flyer, x: Engine.fortRight, y: e.heroMidY, hp: 100_000) }
        _ = run(&e, seconds: 30)
        #expect(e.isFinished)
        #expect(e.heroHP <= 0)
        #expect(e.floorCount == 3)
    }

    @Test func walkersReachTheHeroOnceTheFloorsAreGone() {
        var e = withFloors(1)
        for _ in 0..<4 { e.place(.walker, x: Engine.fortRight + 3.5, hp: 100_000) }
        for _ in 0..<800 where e.floorCount == 1 { _ = e.tick(0.05) }
        #expect(e.floorCount == 0)
        #expect(!e.isFinished)
        #expect(e.heroHP == e.heroMaxHP)
        _ = run(&e, seconds: 60)
        #expect(e.isFinished)
    }

    @Test func aFloorAndItsWeaponAreBoughtSeparately() {
        var e = Engine(seed: 3)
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
        var e = Engine(seed: 1)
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
        var e = Engine(seed: 1)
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
        var e = Engine(seed: 1)
        e.grant(coins: 100_000)
        e.buyFloor()
        for _ in 0..<20 { e.upgrade(floor: e.floors[0].id); e.upgradeHero(); e.upgradeEnergy() }
        #expect(e.floors[0].level == Engine.maxLevel)
        #expect(e.heroHP == Engine.heroMaxHP(level: Engine.maxLevel))
        #expect(e.heroLevel == Engine.maxLevel)
        #expect(e.energyRate == 2.0)
        #expect(Engine.fireRate(4) < Engine.fireRate(5) && Engine.fireRate(5) < Engine.fireRate(10))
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
        #expect(!e.isFinished)
    }

    @Test func weaponsAndTheHeroKillAndPay() {
        var e = Engine(seed: 1)
        addFloor(&e, .rifle)
        e.place(.walker, x: 60)
        let coins = e.coins
        let events = run(&e, seconds: 5)
        #expect(events.contains { if case .killed(.walker, _, _, _) = $0 { true } else { false } })
        #expect(e.coins > coins)
        #expect(e.kills >= 1)
    }

    @Test func blastAndRepairCostEnergy() {
        var e = Engine(seed: 1)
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
        var e = Engine(seed: 9)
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

    @Test func zombiesGetTougherAndThenCompound() {
        let t = Engine.toughness(at:)
        #expect(t(0) == 1 && t(500) > t(250))
        #expect(t(2000) / t(1500) > 1.5)
    }

    @Test func aSpitterStaysBackAndHitsFromThere() {
        var e = withFloors(2)
        e.place(.spitter, x: 80, hp: 100_000)
        let health = { (e: Engine) in e.floors.reduce(0) { $0 + $1.hp } + e.heroHP }
        let full = health(e)
        var events: [Engine.Event] = []
        for _ in 0..<400 { events += e.tick(0.05); if events.contains(where: { if case .splat = $0 { true } else { false } }) { break } }
        #expect(health(e) < full)
        #expect(e.zombies.contains { $0.kind == .spitter && $0.x == Engine.fortRight + Engine.spitRange })
    }

    @Test func theCoilZapsThreeAtOnce() {
        var e = withFloors(0)
        addFloor(&e, .coil)
        for x in [40.0, 48, 56, 62] { e.place(.walker, x: x, hp: 1000) }
        _ = e.tick(0.05)
        #expect(e.floors[0].zap.count == 8)
        #expect(e.zombies.count { $0.hp < 1000 } == 3)
    }

    @Test func permanentUpgradesMakeTheWholeRunStronger() {
        let full = Dictionary(uniqueKeysWithValues: Engine.upgrades.map { ($0.id, $0.maxLevel) })
        var plain = Engine(seed: 1), strong = Engine(perks: full, seed: 1)
        #expect(strong.coins == 280 && strong.energy == 30)
        #expect(strong.heroMaxHP == plain.heroMaxHP * 1.6 && strong.heroHP == strong.heroMaxHP)
        #expect(strong.energyRate > plain.energyRate)
        plain.buyFloor(); strong.buyFloor()
        #expect(strong.floors[0].hp == plain.floors[0].hp * 1.5)
        #expect(strong.restarted().perks == full)
    }

    /// A simple player: buy and upgrade whenever affordable, Repair when hurt.
    static func play(_ seed: UInt64, perks: [String: Int]) -> Engine {
        var e = Engine(perks: perks, seed: seed)
        var t = 0.0
        while !e.isFinished, t < 1800 {
            if let bare = e.floors.first(where: { $0.weapon == nil }) { e.buyWeapon(floor: bare.id) } else { e.buyFloor() }
            if let offer = e.offer { e.choose(offer.first { w in !e.floors.contains { $0.weapon == w } } ?? offer[0]) }
            if let weakest = e.floors.min(by: { $0.level < $1.level }), e.canUpgrade(floor: weakest.id) { e.upgrade(floor: weakest.id) }
            if e.canUpgradeHero && e.heroLevel <= (e.floors.map(\.level).min() ?? 1) { e.upgradeHero() }
            if e.canUpgradeEnergy { e.upgradeEnergy() }
            if e.heroHP < e.heroMaxHP * 0.6 || e.floors.first.map({ $0.hp < e.maxHP($0) * 0.5 }) ?? false { _ = e.repair() }
            if e.energy >= 55 { _ = e.blast() }
            _ = e.tick(0.1)
            t += 0.1
        }
        return e
    }

    @Test func aSensiblePlayerGetsSomewhereAndFurtherWithUpgrades() {
        let full = Dictionary(uniqueKeysWithValues: Engine.upgrades.map { ($0.id, $0.maxLevel) })
        let plain = (1...8).map { Self.play($0, perks: [:]) }, strong = (1...8).map { Self.play($0, perks: full) }
        #expect((plain + strong).allSatisfy { $0.isFinished })
        let a = plain.map(\.score).reduce(0, +) / 8, b = strong.map(\.score).reduce(0, +) / 8
        #expect((900...2200).contains(a) && b > a * 5 / 4, "\(a) m, then \(b) m")
        #expect(plain.allSatisfy { $0.scrap > 50 })
    }

    @Test func survivesASaveRoundTrip() throws {
        var e = Engine(seed: 5)
        e.buyFloor()
        _ = e.tick(1)
        e.buyWeapon(floor: e.floors[0].id)
        let data = try JSONEncoder().encode(e)
        #expect(try JSONDecoder().decode(Engine.self, from: data) == e)
    }
}

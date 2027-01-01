import Foundation
import Testing
@testable import MiloMinigames

struct CoinBounceTests {
    typealias Engine = CoinBounceEngine

    static func run(_ e: inout Engine, for seconds: Double, each: (Engine) -> Void = { _ in }) -> [Engine.Payment] {
        var paid: [Engine.Payment] = []
        for _ in 0..<Int(seconds * 60) {
            paid += e.tick(1.0 / 60)
            each(e)
        }
        return paid
    }

    @Test func coinsDropInAndPayOnThePad() {
        var e = Engine(seed: 4)
        #expect(e.coins.count == Engine.startCoins && e.cash == 0 && !e.hasStarted)
        let paid = Self.run(&e, for: 15)
        #expect(paid.count > 10)
        #expect(paid.allSatisfy { $0.amount == 1 && $0.pad == 0 })
        #expect(e.earned == paid.count && e.cash == paid.count)
        #expect(abs(e.seconds - 15) < 0.01)
    }

    @Test func eachKindPaysThreeTimesTheOneBefore() {
        for (a, b) in zip(Engine.Kind.allCases, Engine.Kind.allCases.dropFirst()) { #expect(b.value == a.value * 3) }
        var e = Engine(testing: [.ruby])
        #expect(Self.run(&e, for: 5).allSatisfy { $0.amount == 81 })
        #expect(e.earned > 0)
    }

    @Test func buyingACoinCostsCashButNotProgress() {
        var e = Engine(testing: [.copper], cash: 12, earned: 40)
        #expect(e.coinPrice == 12)
        let bought = e.buyCoin(), again = e.buyCoin()
        #expect(bought && !again)
        #expect(e.cash == 0 && e.earned == 40 && e.coins.count == 2)
        #expect(e.coinPrice > 12)
    }

    @Test func theDrumHoldsOnlySoManyCoins() {
        var e = Engine(testing: Array(repeating: .copper, count: Engine.maxCoins), cash: 9999)
        #expect(e.coinsFull && !e.canBuyCoin)
        e.merge()
        #expect(e.canBuyCoin)
    }

    @Test func mergeTakesTheLowestPair() throws {
        var e = Engine(testing: [.gold, .copper, .gold, .copper, .emerald], cash: 20)
        let result = e.merge()
        let merged = try #require(result)
        #expect(merged.coin.kind == .gold)
        #expect(e.coins.map(\.kind).sorted { $0.rawValue < $1.rawValue } == [.gold, .gold, .gold, .emerald])
        #expect(e.cash == 0)
    }

    @Test func theBestKindAndOddCoinsDontMerge() {
        var e = Engine(testing: [.sunstone, .sunstone, .copper], cash: 9999)
        #expect(e.mergeKind == nil && !e.canMerge)
        let merged = e.merge()
        #expect(merged == nil)
        #expect(e.cash == 9999)
    }

    @Test func everySixthCoinIsLuckyAndWorthTheBest() throws {
        var e = Engine(testing: [.ruby], cash: 9_999_999)
        for _ in 0..<Engine.luckyEvery { e.buyCoin() }
        let lucky = try #require(e.coins.last)
        #expect(lucky.isLucky && e.coins.filter(\.isLucky).count == 1)
        #expect(e.kind(of: lucky) == .ruby)
        while e.merge() != nil {}
        #expect(e.coins.filter(\.isLucky).count == 1) // It never merges.
    }

    @Test func aBetterPressStampsOldCoinsAgain() {
        var e = Engine(testing: [.copper, .copper, .emerald], cash: 9_999_999_999)
        let improved = e.improvePress()
        #expect(improved && e.coins.map(\.kind) == [.gold, .gold, .emerald])
        e.buyCoin()
        #expect(e.coins.last?.kind == .gold)
        while e.improvePress() {}
        #expect(e.pressFull && e.press.next != nil)
    }

    @Test func polishingPaysMore() {
        var e = Engine(testing: [.emerald], cash: 300)
        let polished = e.polishPads()
        #expect(polished)
        #expect(Self.run(&e, for: 5).allSatisfy { $0.amount == 14 }) // 9 and half again, rounded.
    }

    @Test func aDoublePadPaysTwice() {
        var e = Engine(testing: [.gold], pads: [.double])
        #expect(Self.run(&e, for: 5).allSatisfy { $0.amount == 6 })
    }

    @Test func aJackpotPaysOnEveryTenthHit() {
        var e = Engine(testing: [.copper], pads: [.jackpot])
        let paid = Self.run(&e, for: 60).map(\.amount)
        #expect(paid.count > 20)
        #expect(paid.enumerated().allSatisfy { $0.element == ($0.offset % 10 == 9 ? 15 : 1) })
    }

    @Test func aSparkPadLightsACoinForAnotherPad() {
        var e = Engine(testing: [.copper], pads: [.spark, .plain, .plain])
        var lit = false
        for p in Self.run(&e, for: 60) {
            #expect(p.amount == (p.pad != 0 && lit ? 3 : 1))
            lit = p.pad == 0
        }
    }

    @Test func padsStopAtTheLimitAndEachOnePays() {
        var e = Engine(testing: Array(repeating: .copper, count: 10), cash: 99_999_999)
        while e.buyPad(.double) {}
        #expect(e.pads.count == Engine.maxPads && e.padsFull)
        #expect(Set(Self.run(&e, for: 60).map(\.pad)) == Set(0..<Engine.maxPads))
    }

    @Test func reachingTheGoalWins() {
        var e = Engine(testing: [.copper], earned: Engine.goal - 1)
        _ = Self.run(&e, for: 10)
        #expect(e.isFinished && e.earned == Engine.goal)
        let time = e.seconds
        e.tick(1)
        #expect(e.seconds == time && !e.canBuyCoin)
    }

    /// Coins never leave through a wall, and never stop paying.
    @Test(arguments: [1, 2, 3] as [UInt64]) func coinsStayInTheDrumAndKeepBouncing(seed: UInt64) {
        var e = Engine(seed: seed)
        var lastEarned = 0, quiet = 0.0, longest = 0.0, escaped = 0
        _ = Self.run(&e, for: 200) { now in
            if now.earned == lastEarned { quiet += 1.0 / 60 } else { quiet = 0 }
            lastEarned = now.earned
            longest = max(longest, quiet)
            for c in now.coins where c.state == .drum {
                if c.x < 13 || c.x > 87 || c.y > 125 { escaped += 1 }
            }
        }
        #expect(escaped == 0)
        #expect(longest < 5)
    }

    /// Someone who buys whatever they can gets there in a fair time, whichever
    /// Pads they like.
    @Test(arguments: Engine.PadKind.choices) func theGoalTakesAFewMinutes(pad: Engine.PadKind) {
        var e = Engine(seed: 11)
        while !e.isFinished, e.seconds < 1500 {
            e.tick(2)
            if e.improvePress() || e.buyPad(pad) || e.polishPads() || e.merge() != nil { continue }
            e.buyCoin()
        }
        #expect(e.isFinished)
        #expect((240...1200).contains(e.seconds), "\(e.seconds)")
    }

    @Test func aSaveResumesTheSameGame() throws {
        var e = Engine(seed: 9)
        _ = Self.run(&e, for: 12)
        var copy = try JSONDecoder().decode(Engine.self, from: JSONEncoder().encode(e))
        #expect(copy == e)
        let replay = Self.run(&copy, for: 5), original = Self.run(&e, for: 5)
        #expect(replay == original)
    }

    @MainActor @Test func aRaceKeepsItsFastestTime() {
        let d = UserDefaults(suiteName: "CoinBounceTests")!
        d.removePersistentDomain(forName: "CoinBounceTests")
        let best = BestScores(defaults: d), store = SaveStore(directory: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString))
        let session = RunSession<Engine>(gameID: "coinBounce", store: store, best: best)
        session.play(Engine(testing: [.copper], earned: Engine.goal - 1))
        session.change { $0.tick(10) }
        #expect(session.isNewBest && session.fastest != nil && best.best(for: "coinBounce") == 0)
    }
}

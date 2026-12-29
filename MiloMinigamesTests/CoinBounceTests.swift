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
        var e = Engine(difficulty: .easy, seed: 4)
        #expect(e.coins.count == Engine.startCoins && e.cash == 0)
        let paid = Self.run(&e, for: 15)
        #expect(paid.count > 10)
        #expect(paid.allSatisfy { $0.amount == 1 && $0.pad == 0 })
        #expect(e.earned == paid.count && e.cash == paid.count)
    }

    @Test func aBetterCoinPaysItsValue() {
        var e = Engine(testing: .hard, kinds: [.ruby])
        let paid = Self.run(&e, for: 5)
        #expect(paid.allSatisfy { $0.amount == 81 })
        #expect(e.earned > 0)
    }

    @Test func buyingACoinCostsCashButNotProgress() {
        var e = Engine(testing: .easy, cash: 10, earned: 40, kinds: [.copper])
        #expect(e.coinPrice == 10)
        let bought = e.buyCoin()
        #expect(bought)
        #expect(e.cash == 0 && e.earned == 40 && e.coins.count == 2)
        #expect(e.coinPrice > 10)
        let again = e.buyCoin()
        #expect(!again)
    }

    @Test func theDrumHoldsOnlySoManyCoins() {
        var e = Engine(testing: .easy, cash: 9999, kinds: Array(repeating: .copper, count: Engine.maxCoins))
        #expect(e.coinsFull && !e.canBuyCoin)
        e.merge()
        #expect(e.canBuyCoin)
    }

    @Test func mergeTakesTheLowestPair() throws {
        var e = Engine(testing: .easy, cash: 15, kinds: [.gold, .copper, .gold, .copper, .emerald])
        let result = e.merge()
        let merged = try #require(result)
        #expect(merged.coin.kind == .gold)
        #expect(e.coins.map(\.kind).sorted { $0.rawValue < $1.rawValue } == [.gold, .gold, .gold, .emerald])
        #expect(e.cash == 0)
    }

    @Test func diamondsAndOddCoinsDontMerge() {
        var e = Engine(testing: .easy, cash: 9999, kinds: [.diamond, .diamond, .copper])
        #expect(e.mergeKind == nil && !e.canMerge)
        let merged = e.merge()
        #expect(merged == nil)
        #expect(e.cash == 9999)
    }

    @Test func padsStopAtTheLimitAndEachOnePays() {
        var e = Engine(testing: .hard, cash: 99999, kinds: Array(repeating: .copper, count: 10))
        while e.buyPad() {}
        #expect(e.pads == Engine.maxPads && e.padsFull)
        let pads = Set(Self.run(&e, for: 60).map(\.pad))
        #expect(pads == Set(0..<Engine.maxPads))
    }

    @Test func reachingTheGoalWins() {
        var e = Engine(testing: .easy, earned: Engine.goal(.easy) - 1, kinds: [.copper])
        _ = Self.run(&e, for: 10)
        #expect(e.isWon && e.isFinished && e.timeLeft > 0)
        #expect(e.earned == Engine.goal(.easy))
    }

    @Test func runningOutOfTimeLoses() {
        var e = Engine(testing: .easy, cash: 500, kinds: [.copper], timeLeft: 1)
        _ = Self.run(&e, for: 2)
        #expect(e.isFinished && !e.isWon)
        #expect(!e.canBuyCoin && !e.canBuyPad)
    }

    /// Coins never leave through a wall, and never stop paying.
    @Test(arguments: [1, 2, 3] as [UInt64]) func coinsStayInTheDrumAndKeepBouncing(seed: UInt64) {
        var e = Engine(difficulty: .hard, seed: seed)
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

    /// Buying steadily reaches every goal in time; never merging doesn't.
    @Test func goalsNeedMerging() {
        func play(_ d: PuzzleDifficulty, merging: Bool) -> Bool {
            var e = Engine(difficulty: d, seed: 11)
            while !e.isFinished {
                e.tick(3)
                if merging, e.merge() != nil { continue }
                if !e.buyCoin(), merging { e.buyPad() }
            }
            return e.isWon
        }
        for d in PuzzleDifficulty.allCases { #expect(play(d, merging: true)) }
        #expect(!play(.easy, merging: false))
    }

    @Test func aSaveResumesTheSameGame() throws {
        var e = Engine(difficulty: .medium, seed: 9)
        _ = Self.run(&e, for: 12)
        var copy = try JSONDecoder().decode(Engine.self, from: JSONEncoder().encode(e))
        #expect(copy == e)
        let replay = Self.run(&copy, for: 5), original = Self.run(&e, for: 5)
        #expect(replay == original)
    }
}

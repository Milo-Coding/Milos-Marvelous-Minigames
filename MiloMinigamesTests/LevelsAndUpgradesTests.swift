import Foundation
import Testing
@testable import MiloMinigames

struct LevelsTests {
    @Test func everyFifthLevelIsAHarderChallenge() {
        #expect((1...10).filter(LevelCurve.isChallenge) == [5, 10])
        for level in stride(from: 5, through: 40, by: 5) {
            #expect(LevelCurve.difficulty(level) > LevelCurve.difficulty(level - 1))
            #expect(LevelCurve.difficulty(level) > LevelCurve.difficulty(level + 1))
        }
    }

    @Test func difficultyClimbsThenHolds() {
        #expect(LevelCurve.difficulty(1) == 0)
        #expect(LevelCurve.difficulty(60) == 1)
        #expect(LevelCurve.difficulty(999) == 1)
        let plain = (1...61).filter { !LevelCurve.isChallenge($0) }.map(LevelCurve.difficulty)
        #expect(plain == plain.sorted())
    }

    @Test func seedsAreStableAndDiffer() {
        #expect(LevelCurve.seed(1, gameID: "a") == LevelCurve.seed(1, gameID: "a"))
        #expect(Set((1...200).map { LevelCurve.seed($0, gameID: "a") }).count == 200)
        #expect(LevelCurve.seed(1, gameID: "a") != LevelCurve.seed(1, gameID: "b"))
    }

    @Test func winningOpensTheNextLevelAndKeepsTheBestStars() {
        var p = LevelProgress()
        #expect(p.newest == 1)
        p.win(1, stars: 2)
        #expect(p.newest == 2 && p.totalStars == 2)
        p.win(1, stars: 1)
        #expect(p.stars[1] == 2)
        p.win(1, stars: 3)
        #expect(p.stars[1] == 3 && p.newest == 2)
        p.win(7, stars: 3)
        #expect(p.newest == 2, "a locked level can't be won")
    }

    @Test func threeLossesOnTheNewestLevelAllowASkip() {
        var p = LevelProgress()
        p.win(1, stars: 3)
        for _ in 0..<5 { p.lose(1) }
        #expect(!p.canSkip, "losing a replay doesn't count")
        p.skip()
        #expect(p.newest == 2)
        for _ in 0..<3 { p.lose(2) }
        #expect(p.canSkip)
        p.skip()
        #expect(p.newest == 3 && p.stars[2] == 0 && !p.canSkip)
        // Coming back to a skipped level earns its stars.
        p.win(2, stars: 2)
        #expect(p.stars[2] == 2)
    }

    @Test func progressIsKeptPerGame() {
        let store = LevelStore(defaults: UserDefaults(suiteName: "levels-\(UUID())")!)
        store.update("a") { $0.win(1, stars: 3) }
        #expect(store.progress(for: "a").newest == 2)
        #expect(store.progress(for: "b").newest == 1)
    }
}

struct UpgradeTests {
    private let damage = PermanentUpgrade(id: "damage", title: "Damage", iconSystemName: "bolt", costs: [10, 20]) { "+\($0 * 10)%" }

    @Test func buyingSpendsUpToTheCap() {
        var p = UpgradeProgress()
        let broke = p.buy(damage)
        p.earn(35)
        let bought = [p.buy(damage), p.buy(damage)]
        #expect(!broke && bought == [true, true])
        #expect(p.balance == 5 && p.level("damage") == 2)
        p.earn(100)
        let pastCap = p.buy(damage)
        #expect(!pastCap && p.nextCost(damage) == nil)
    }

    @Test func refundsGiveBackExactlyWhatWasPaid() {
        var p = UpgradeProgress()
        p.earn(31)
        p.buy(damage); p.buy(damage)
        p.refundAll()
        #expect(p.balance == 31 && p.level("damage") == 0)
        p.refundAll()
        #expect(p.balance == 31)
    }

    @Test func progressIsKept() {
        let store = UpgradeStore(defaults: UserDefaults(suiteName: "upgrades-\(UUID())")!)
        store.update("a") { $0.earn(10); $0.buy(damage) }
        #expect(store.progress(for: "a").level("damage") == 1)
    }
}

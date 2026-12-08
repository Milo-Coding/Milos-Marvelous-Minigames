import Foundation
import Testing
@testable import MiloMinigames

struct ArenaDraftTests {
    typealias Engine = ArenaDraftEngine

    static func army(_ units: [(Engine.UnitKind, Int)]) -> Engine.Army {
        var a = Engine.Army()
        for (k, n) in units { a.apply(.units(k, n)) }
        return a
    }

    /// Plays the battle out.
    static func fight(_ e: inout Engine) {
        var t = 0.0
        while e.phase == .battle, t < 100 {
            e.tick(0.1)
            t += 0.1
        }
    }

    static func draft(_ e: inout Engine) {
        while e.phase == .drafting { try! e.pick(0) }
    }

    @Test func aRunStartsWithThreePicksFromPairs() {
        let e = Engine(difficulty: .medium, seed: 1)
        #expect(e.phase == .drafting)
        #expect(e.picksLeft == 3)
        #expect(e.offer.count == 2)
        #expect(e.offer[0] != e.offer[1])
        #expect(e.player.total == 0)
        #expect(e.playerHearts == 3 && e.rivalHearts == 3)
    }

    @Test func theFirstOfferHasNoUpgrades() {
        for seed in 0..<40 {
            let e = Engine(difficulty: .easy, seed: UInt64(seed))
            #expect(e.offer.allSatisfy { !$0.isUpgrade })
        }
    }

    @Test func upgradesOnlyComeForKindsYouHave() {
        for seed in 0..<30 {
            var e = Engine(difficulty: .easy, seed: UInt64(seed))
            while e.phase == .drafting {
                for card in e.offer where card.isUpgrade { #expect(e.player.count(card.kind) > 0) }
                try! e.pick(1)
            }
        }
    }

    @Test func theRivalsPicksAreRevealedWhenTheBattleStarts() throws {
        var e = Engine(difficulty: .hard, seed: 3)
        #expect(e.rival.total == 0)
        #expect(e.rivalPicks.count == 3)
        Self.draft(&e)
        #expect(e.phase == .battle)
        #expect(e.rival.total > 0)
        #expect(e.rivalPicks.isEmpty)
        let b = try #require(e.battle)
        #expect(b.alive(.player) == e.player.total)
        #expect(b.alive(.rival) == e.rival.total)
    }

    @Test func armiesLineUpOnTheirOwnHalves() {
        var id = 0
        let a = Self.army([(.footman, 12), (.archer, 9), (.giant, 2), (.rider, 4), (.bomber, 4), (.healer, 4)])
        let mine = Engine.formation(a, side: .player, firstID: &id)
        let theirs = Engine.formation(a, side: .rival, firstID: &id)
        #expect(mine.count == a.total)
        #expect(mine.allSatisfy { $0.y > Engine.height / 2 })
        #expect(theirs.allSatisfy { $0.y < Engine.height / 2 })
        // Archers stand behind the Footmen.
        let archers = mine.filter { $0.kind == .archer }.map(\.y).min()!
        let footmen = mine.filter { $0.kind == .footman }.map(\.y).max()!
        #expect(archers > footmen)
        #expect(Set(theirs.map(\.id)).isDisjoint(with: mine.map(\.id)))
    }

    @Test func theWipedOutSideLosesAHeart() {
        var e = Engine(difficulty: .easy, seed: 4)
        e.setArmies(player: Self.army([(.footman, 12)]), rival: Self.army([(.hound, 2)]))
        Self.fight(&e)
        #expect(e.phase == .roundOver)
        #expect(e.lastResult == .won)
        #expect(e.rivalHearts == 2)
        #expect(e.playerHearts == 3)
    }

    @Test func laterRoundsHaveTwoPicksAndArmiesCarryOver() {
        var e = Engine(difficulty: .easy, seed: 5)
        Self.draft(&e)
        Self.fight(&e)
        let before = e.player
        e.proceed()
        #expect(e.round == 2)
        #expect(e.picksLeft == 2)
        #expect(e.player == before)
    }

    @Test func shieldbearersShrugOffArrows() {
        var a = Engine(difficulty: .easy, seed: 6)
        a.setArmies(player: Self.army([(.archer, 3)]), rival: Self.army([(.shieldbearer, 1)]))
        var b = Engine(difficulty: .easy, seed: 6)
        var tough = Self.army([(.footman, 1)])
        for _ in 0..<3 { tough.apply(.tougher(.footman)) }
        b.setArmies(player: Self.army([(.archer, 3)]), rival: tough)
        for _ in 0..<60 { a.tick(0.1); b.tick(0.1) }
        let shield = a.battle!.fighters.first { $0.side == .rival }
        let footman = b.battle!.fighters.first { $0.side == .rival }
        #expect((shield?.hp ?? 0) > (footman?.hp ?? 0))
    }

    @Test func aBomberHitsACrowd() {
        var e = Engine(difficulty: .easy, seed: 7)
        e.setArmies(player: Self.army([(.bomber, 1)]), rival: Self.army([(.hound, 12)]))
        var t = 0.0
        while e.battle!.blasts.isEmpty, t < 20 { e.tick(0.05); t += 0.05 }
        let hurt = e.battle!.fighters.filter { $0.side == .rival && $0.hp < $0.maxHP }.count
        #expect(hurt + (12 - e.battle!.alive(.rival)) >= 2)
        #expect(e.battle!.alive(.player) == 0 || e.phase != .battle)
    }

    @Test func healersMendTheirAllies() {
        var e = Engine(difficulty: .easy, seed: 8)
        var mine = Self.army([(.shieldbearer, 1), (.healer, 2)])
        for _ in 0..<3 { mine.apply(.tougher(.shieldbearer)) }
        e.setArmies(player: mine, rival: Self.army([(.footman, 1)]))
        var plain = Engine(difficulty: .easy, seed: 8)
        var alone = Self.army([(.shieldbearer, 1)])
        for _ in 0..<3 { alone.apply(.tougher(.shieldbearer)) }
        plain.setArmies(player: alone, rival: Self.army([(.footman, 1)]))
        for _ in 0..<120 { e.tick(0.1); plain.tick(0.1) }
        let healed = e.battle!.fighters.first { $0.kind == .shieldbearer }!.hp
        let unhealed = plain.battle!.fighters.first { $0.kind == .shieldbearer }!.hp
        #expect(healed > unhealed)
    }

    @Test func aGiantKnocksFoesBack() {
        var e = Engine(difficulty: .easy, seed: 9)
        e.setArmies(player: Self.army([(.giant, 1)]), rival: Self.army([(.footman, 4)]))
        var t = 0.0
        while e.battle!.blasts.isEmpty, t < 20 { e.tick(0.05); t += 0.05 }
        #expect(!e.battle!.blasts.isEmpty)
    }

    @Test func winningAMatchBringsAStrongerRival() {
        var e = Engine(difficulty: .medium, seed: 10)
        for _ in 0..<3 {
            if e.phase == .drafting { Self.draft(&e) }
            e.setArmies(player: Self.army([(.giant, 6)]), rival: Self.army([(.hound, 1)]))
            Self.fight(&e)
            if !e.matchWon { e.proceed() }
        }
        #expect(e.matchWon)
        #expect(e.matchesWon == 1)
        #expect(e.score == 1)
        e.proceed()
        #expect(e.match == 2)
        #expect(e.round == 1)
        #expect(e.playerHearts == 3 && e.rivalHearts == 3)
        #expect(e.player.total == 0)
        // The new Rival's units are hardier.
        #expect(e.rival.vigor > Engine(difficulty: .medium, seed: 10).rival.vigor)
    }

    @Test func losingTheLastHeartEndsTheRun() {
        var e = Engine(difficulty: .easy, seed: 11)
        for _ in 0..<3 {
            if e.phase == .drafting { Self.draft(&e) }
            e.setArmies(player: Self.army([(.hound, 1)]), rival: Self.army([(.giant, 6)]))
            Self.fight(&e)
            if e.phase == .roundOver { e.proceed() }
        }
        #expect(e.isOver)
        #expect(e.playerHearts == 0)
        #expect(e.score == 0)
    }

    @Test func aBattleIsTheSameEveryTime() {
        var a = Engine(difficulty: .hard, seed: 12)
        Self.draft(&a)
        var b = a
        Self.fight(&a)
        for _ in 0..<2000 where b.phase == .battle { b.tick(0.016 * 3) }
        #expect(a.lastResult == b.lastResult)
        #expect(a.battle?.fighters == b.battle?.fighters)
    }

    @Test func aSaveMidBattleReplaysItFromTheStart() throws {
        var e = Engine(difficulty: .hard, seed: 13)
        Self.draft(&e)
        let fresh = e
        for _ in 0..<40 { e.tick(0.1) }
        let saved = try JSONDecoder().decode(Engine.self, from: JSONEncoder().encode(e.savable))
        #expect(saved == fresh)
    }
}

/// A sensible player against each difficulty's Rivals.
struct ArenaDraftBalanceTests {
    typealias Engine = ArenaDraftEngine

    static func botRun(_ d: PuzzleDifficulty, seed: UInt64) -> Engine {
        var e = Engine(difficulty: d, seed: seed)
        var guardCount = 0
        while !e.isOver, guardCount < 400 {
            guardCount += 1
            switch e.phase {
            case .drafting:
                let card = Engine.bestCard(e.offer, own: e.player, against: e.rival)
                try! e.pick(e.offer.firstIndex(of: card)!)
            case .battle:
                while e.phase == .battle { e.tick(0.5) }
            case .roundOver:
                e.proceed()
            case .runOver:
                break
            }
        }
        return e
    }

    @Test func harderRivalsEndRunsSooner() {
        var avg: [PuzzleDifficulty: Double] = [:]
        for d in PuzzleDifficulty.allCases {
            let runs = (1...12).map { Self.botRun(d, seed: UInt64($0)).matchesWon }
            avg[d] = Double(runs.reduce(0, +)) / Double(runs.count)
        }
        // About 8 Matches on Easy and 3 on Hard for a sensible drafter.
        #expect(avg[.easy]! >= 6)
        #expect(avg[.hard]! >= 2)
        #expect(avg[.easy]! > avg[.medium]!)
        #expect(avg[.medium]! >= avg[.hard]!)
    }
}

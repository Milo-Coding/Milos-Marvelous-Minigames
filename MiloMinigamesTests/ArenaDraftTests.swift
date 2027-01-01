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
        let e = Engine(seed: 1)
        #expect(e.phase == .drafting)
        #expect(e.picksLeft == 3)
        #expect(e.offer.count == 2)
        #expect(e.offer[0] != e.offer[1])
        #expect(e.player.total == 0)
        #expect(e.playerHearts == 2 && e.rivalHearts == 2)
    }

    @Test func theFirstOfferHasNoUpgrades() {
        for seed in 0..<40 {
            let e = Engine(seed: UInt64(seed))
            #expect(e.offer.allSatisfy { !$0.isUpgrade })
        }
    }

    @Test func upgradesOnlyComeForKindsYouHave() {
        for seed in 0..<30 {
            var e = Engine(seed: UInt64(seed))
            while e.phase == .drafting {
                for card in e.offer where card.isUpgrade { #expect(e.player.count(card.kind) > 0) }
                try! e.pick(1)
            }
        }
    }

    @Test func theRivalsPicksAreRevealedWhenTheBattleStarts() throws {
        var e = Engine(seed: 3)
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
        var e = Engine(seed: 4)
        e.setArmies(player: Self.army([(.footman, 12)]), rival: Self.army([(.hound, 2)]))
        Self.fight(&e)
        #expect(e.phase == .roundOver)
        #expect(e.lastResult == .won)
        #expect(e.rivalHearts == 1)
        #expect(e.playerHearts == 2)
    }

    @Test func laterRoundsHaveTwoPicksAndArmiesCarryOver() {
        var e = Engine(seed: 5)
        Self.draft(&e)
        Self.fight(&e)
        let before = e.player
        e.proceed()
        #expect(e.round == 2)
        #expect(e.picksLeft == 2)
        #expect(e.player == before)
    }

    @Test func shieldbearersShrugOffArrows() {
        var a = Engine(seed: 6)
        a.setArmies(player: Self.army([(.archer, 3)]), rival: Self.army([(.shieldbearer, 1)]))
        var b = Engine(seed: 6)
        var tough = Self.army([(.footman, 1)])
        for _ in 0..<3 { tough.apply(.tougher(.footman)) }
        b.setArmies(player: Self.army([(.archer, 3)]), rival: tough)
        for _ in 0..<60 { a.tick(0.1); b.tick(0.1) }
        let shield = a.battle!.fighters.first { $0.side == .rival }
        let footman = b.battle!.fighters.first { $0.side == .rival }
        #expect((shield?.hp ?? 0) > (footman?.hp ?? 0))
    }

    @Test func aBomberHitsACrowd() {
        var e = Engine(seed: 7)
        e.setArmies(player: Self.army([(.bomber, 1)]), rival: Self.army([(.hound, 12)]))
        var t = 0.0
        while e.battle!.blasts.isEmpty, t < 20 { e.tick(0.05); t += 0.05 }
        let hurt = e.battle!.fighters.filter { $0.side == .rival && $0.hp < $0.maxHP }.count
        #expect(hurt + (12 - e.battle!.alive(.rival)) >= 2)
        #expect(e.battle!.alive(.player) == 0 || e.phase != .battle)
    }

    @Test func healersMendTheirAllies() {
        var e = Engine(seed: 8)
        var mine = Self.army([(.shieldbearer, 1), (.healer, 2)])
        for _ in 0..<3 { mine.apply(.tougher(.shieldbearer)) }
        e.setArmies(player: mine, rival: Self.army([(.footman, 1)]))
        var plain = Engine(seed: 8)
        var alone = Self.army([(.shieldbearer, 1)])
        for _ in 0..<3 { alone.apply(.tougher(.shieldbearer)) }
        plain.setArmies(player: alone, rival: Self.army([(.footman, 1)]))
        for _ in 0..<120 { e.tick(0.1); plain.tick(0.1) }
        let healed = e.battle!.fighters.first { $0.kind == .shieldbearer }!.hp
        let unhealed = plain.battle!.fighters.first { $0.kind == .shieldbearer }!.hp
        #expect(healed > unhealed)
    }

    @Test func aGiantKnocksFoesBack() {
        var e = Engine(seed: 9)
        e.setArmies(player: Self.army([(.giant, 1)]), rival: Self.army([(.footman, 4)]))
        var t = 0.0
        while e.battle!.blasts.isEmpty, t < 20 { e.tick(0.05); t += 0.05 }
        #expect(!e.battle!.blasts.isEmpty)
    }

    /// Wins the Match being played.
    static func win(_ e: inout Engine) {
        while !e.matchWon {
            if e.phase == .drafting { draft(&e) }
            e.setArmies(player: army([(.giant, 6)]), rival: army([(.hound, 1)]))
            fight(&e)
            if !e.matchWon { e.proceed() }
        }
    }

    @Test func winningAMatchTrainsAKindForTheWholeClimb() throws {
        var e = Engine(seed: 10)
        Self.win(&e)
        #expect(e.matchesWon == 1 && e.score == 1)
        e.proceed()
        #expect(e.phase == .training && e.match == 2)
        #expect(e.offer.count == 3 && e.offer.allSatisfy(\.isUpgrade))
        #expect(Set(e.offer.map(\.kind)).count == 3)
        try e.pick(0)
        #expect(e.phase == .drafting && e.round == 1)
        #expect(e.playerHearts == 2 && e.rivalHearts == 2)
        #expect(e.player == e.training && e.player.total == 0)
        #expect((e.training.tough + e.training.strong).reduce(0, +) == 1)
        // The new Rival's units are hardier.
        #expect(e.rival.vigor > Engine(seed: 10).rival.vigor)
        Self.win(&e)
        e.proceed()
        #expect((e.player.tough + e.player.strong).reduce(0, +) == 1)
    }

    @Test func theChampionStandsOnTheEleventhRungWithThreeHearts() throws {
        var e = Engine(seed: 14)
        for rung in 1...Engine.rivals.count {
            #expect(e.match == rung && !e.hasWonTheClimb)
            #expect(e.rivalHearts == (rung == 11 ? 3 : 2) && e.playerHearts == e.rivalHearts)
            Self.win(&e)
            if rung < Engine.rivals.count { e.proceed(); try e.pick(0) }
        }
        #expect(e.hasWonTheClimb && !e.isFinished)
        let champion = e.rival.vigor
        e.proceed()
        try e.pick(0)
        #expect(e.opponent == Engine.rivals[0] && e.rival.vigor > champion)
    }

    @Test func rivalsFavorTheirOwnUnits() {
        #expect(Set(Engine.rivals.map(\.name)).count == Engine.rivals.count)
        var own = 0, all = 0
        for seed in 0..<60 {
            let e = Engine(seed: UInt64(seed))
            own += e.rivalPicks.count { $0.kind == .footman }
            all += e.rivalPicks.count
        }
        #expect(Double(own) / Double(all) > 0.35)
    }

    @Test func losingTheLastHeartEndsTheClimb() {
        var e = Engine(seed: 11)
        while !e.isFinished {
            if e.phase == .drafting { Self.draft(&e) }
            e.setArmies(player: Self.army([(.hound, 1)]), rival: Self.army([(.giant, 6)]))
            Self.fight(&e)
            e.proceed()
        }
        #expect(e.playerHearts == 0 && e.round == 2 && e.score == 0)
    }

    @Test func aBattleIsTheSameEveryTime() {
        var a = Engine(seed: 12)
        Self.draft(&a)
        var b = a
        Self.fight(&a)
        for _ in 0..<2000 where b.phase == .battle { b.tick(0.016 * 3) }
        #expect(a.lastResult == b.lastResult)
        #expect(a.battle?.fighters == b.battle?.fighters)
    }

    @Test func aSaveMidBattleGoesOnTheSame() throws {
        var e = Engine(seed: 13)
        Self.draft(&e)
        for _ in 0..<40 { e.tick(0.1) }
        var copy = try JSONDecoder().decode(Engine.self, from: JSONEncoder().encode(e))
        #expect(copy == e)
        Self.fight(&e)
        Self.fight(&copy)
        #expect(copy.lastResult == e.lastResult)
    }
}

/// Players of different sense, climbing.
struct ArenaDraftBalanceTests {
    typealias Engine = ArenaDraftEngine

    static func climb(seed: UInt64, sensibly: Bool) -> Int {
        var e = Engine(seed: seed), g = SeededGenerator(seed: seed + 50)
        while !e.isFinished, e.match < 30 {
            switch e.phase {
            case .training: try! e.pick(0)
            case .drafting:
                let card = sensibly ? Engine.bestCard(e.offer, own: e.player, against: e.rival) : e.offer.randomElement(using: &g)!
                try! e.pick(e.offer.firstIndex(of: card)!)
            case .battle: e.tick(0.5)
            case .roundOver: e.proceed()
            case .runOver: break
            }
        }
        return e.matchesWon
    }

    @Test(arguments: [true, false]) func draftingWellClimbsHigher(sensibly: Bool) {
        let climbs = (1...16).map { Self.climb(seed: $0, sensibly: sensibly) }
        let mean = Double(climbs.reduce(0, +)) / 16
        #expect((sensibly ? 6.5...11 : 2...6).contains(mean), "\(mean)")
    }
}

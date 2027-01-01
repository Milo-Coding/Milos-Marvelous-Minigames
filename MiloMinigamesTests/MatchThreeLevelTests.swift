import Foundation
import Testing
@testable import MiloMinigames

struct MatchThreeLevelTests {
    typealias Engine = MatchThreeEngine
    typealias Gem = MatchThreeEngine.Gem

    /// No matches, and swapping 2 and 10 lines up three 0s in the top row.
    private func board() -> [Gem] {
        var kinds = (0..<64).map { i in (i % 8 + 2 * (i / 8) + (i / 8 >= 3 ? 1 : 0)) % 6 }
        kinds[0] = 0; kinds[1] = 0; kinds[2] = 3; kinds[10] = 0
        return kinds.enumerated().map { Gem(id: $0.offset, kind: $0.element) }
    }

    private func game(_ goals: [Engine.Goal], moves: Int = 10, ice: [Int: Int] = [:]) -> Engine {
        Engine(config: .init(kinds: 6, goals: goals, moves: moves), board: board(), ice: (0..<64).map { ice[$0] ?? 0 })
    }

    @Test func clearingAGemBreaksOneLayerOfItsIce() throws {
        var e = game([.ice], ice: [0: 1, 1: 2, 63: 1])
        #expect(Engine.matches(in: e.board).isEmpty)
        let steps = try e.applyRecordingSteps(.init(2, 10))
        let first = try #require(steps.first { $0.kind == .clear })
        #expect(first.ice[0] == 0)
        #expect(first.ice[1] == 1)
        #expect(first.ice[63] == 1)
        #expect(!e.isWon)
    }

    @Test func collectingCountsOnlyItsKind() throws {
        var e = game([.collect(kind: 0, count: 3)])
        #expect(e.missing(e.goals[0]) == 3)
        try e.apply(.init(2, 10))
        #expect(e.missing(e.goals[0]) == 0)
        #expect(e.isWon)
        #expect(e.stars == 3)
    }

    /// Four in a line leaves a Powerup, but all four gems count.
    @Test func aGemThatBecomesAPowerupIsCollectedToo() throws {
        var gems = board()
        gems[3] = Gem(id: 3, kind: 0)
        var e = Engine(config: .init(kinds: 6, goals: [.collect(kind: 0, count: 50)], moves: 5), board: gems)
        let steps = try e.applyRecordingSteps(.init(2, 10))
        #expect(steps.first { $0.kind == .clear }?.collected[0] == 4)
    }

    @Test func everyGoalHasToBeMet() throws {
        var e = game([.collect(kind: 0, count: 3), .score(1_000_000)], moves: 1)
        try e.apply(.init(2, 10))
        #expect(!e.isWon)
        #expect(e.isLost)
    }

    @Test(arguments: 1...70)
    func levelsAreFair(level: Int) {
        let e = Engine(level: level)
        #expect(e == Engine(level: level))
        #expect(!e.isFinished)
        #expect(e.goals.count == Set(e.goals).count)
        #expect(e.goals.contains(.ice) == (e.iceLeft > 0))
        #expect(e.iceLeft == e.iceAtStart)
        #expect(e.goals.count >= (LevelCurve.isChallenge(level) ? 2 : 1))
        #expect(e.restarted() == e)
    }

    @Test func unlimitedNeverEnds() throws {
        var e = Engine(level: Engine.unlimitedLevel)
        for _ in 0..<40 { try e.apply(try #require(e.legalMoves().first)) }
        #expect(e.movesPlayed == 40)
        #expect(!e.isFinished)
        // Starting over deals a new board.
        #expect(e.restarted().board.map(\.kind) != Engine(level: 0).board.map(\.kind))
    }

    @Test func saveRoundTrips() throws {
        var e = Engine(level: 10)
        try e.apply(try #require(e.legalMoves().first))
        #expect(try JSONDecoder().decode(Engine.self, from: JSONEncoder().encode(e)) == e)
    }

    @MainActor @Test func unlimitedLeavesThePathAlone() {
        let store = SaveStore(directory: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString))
        let levels = LevelStore(defaults: UserDefaults(suiteName: UUID().uuidString)!)
        let game = MatchThreeGame(store: store, levels: levels)
        game.session.show(Engine(level: Engine.unlimitedLevel))
        game.showBoard()
        #expect(game.shown.cells.count == 64)
        #expect(!game.session.canSkip)
        game.session.showPath()
        #expect(game.session.saved?.isUnlimited == true)
        #expect(game.session.progress.newest == 1)
    }
}

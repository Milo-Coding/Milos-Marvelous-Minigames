import Foundation
import Testing
@testable import MiloMinigames

/// Plays greedily (best immediate score) until the game ends; nil if it lost.
private func greedyWin(seed: UInt64) throws -> MatchThreeEngine? {
    var e = MatchThreeEngine(difficulty: .easy, seed: seed)
    while !e.isFinished {
        var best: MatchThreeEngine?
        for m in e.legalMoves() {
            var c = e
            try c.apply(m)
            if best == nil || c.score > best!.score { best = c }
        }
        e = best!
    }
    return e.didWin ? e : nil
}

private func anyWonGame() throws -> MatchThreeEngine {
    for seed in 0..<20 {
        if let won = try greedyWin(seed: UInt64(seed)) { return won }
    }
    Issue.record("No greedy win in 20 seeds")
    throw CancellationError()
}

struct MatchThreeUnlimitedEngineTests {
    @Test func unlimitedNeverFinishesAndCountsMovesUp() throws {
        var e = MatchThreeEngine(difficulty: .easy, seed: 5, unlimited: true)
        for _ in 0..<40 {
            try e.apply(try #require(e.legalMoves().first))
        }
        #expect(e.movesPlayed == 40)
        #expect(e.movesLeft == MatchThreeDifficulty.easy.moves)
        #expect(!e.isFinished)
        #expect(!e.didWin)
    }

    @Test func keepPlayingKeepsBoardAndScore() throws {
        var e = try anyWonGame()
        let (board, score, played) = (e.board, e.score, e.movesPlayed)
        #expect(e.isFinished)
        e.continueUnlimited()
        #expect(e.isUnlimited)
        #expect(!e.isFinished)
        #expect(e.board == board)
        #expect(e.score == score)
        #expect(e.movesPlayed == played)
        try e.apply(try #require(e.legalMoves().first))
        #expect(e.movesPlayed == played + 1)
        #expect(e.score > score)
    }

    @Test func savesFromBeforeUnlimitedModeStillLoad() throws {
        var e = MatchThreeEngine(difficulty: .medium, seed: 8)
        try e.apply(try #require(e.legalMoves().first))
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(e)) as? [String: Any])
        json["unlimited"] = nil
        json["playedCount"] = nil
        let old = try JSONDecoder().decode(MatchThreeEngine.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(!old.isUnlimited)
        #expect(old.movesPlayed == 1)
        #expect(old.movesLeft == MatchThreeDifficulty.medium.moves - 1)
    }
}

@MainActor
struct MatchThreeUnlimitedGameTests {
    private func tempStore() -> SaveStore {
        SaveStore(directory: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString))
    }

    @Test func unlimitedGameSavesAndResumesInUnlimitedMode() async throws {
        let store = tempStore()
        let game = MatchThreeGame(store: store)
        game.newGame(.unlimited)
        let move = try #require(game.engine?.legalMoves().first)
        await game.swap(move.a, move.b)
        #expect(game.newGameNeedsConfirmation)

        let reopened = MatchThreeGame(store: store)
        reopened.loadSave()
        #expect(reopened.pendingSave?.isUnlimited == true)
        #expect(reopened.pendingSave?.movesPlayed == 1)
    }

    @Test func endingUnlimitedGameClearsSaveAndStopsInput() async throws {
        let store = tempStore()
        let game = MatchThreeGame(store: store)
        game.newGame(.unlimited)
        let move = try #require(game.engine?.legalMoves().first)
        await game.swap(move.a, move.b)
        #expect(store.hasSave(for: MatchThreeGame.gameID))

        game.endUnlimitedGame()
        #expect(game.runEnded)
        #expect(game.isOver)
        #expect(!game.newGameNeedsConfirmation)
        #expect(!store.hasSave(for: MatchThreeGame.gameID))
        let before = game.engine
        if let next = game.engine?.legalMoves().first { await game.swap(next.a, next.b) }
        #expect(game.engine == before)
        game.persist()
        #expect(!store.hasSave(for: MatchThreeGame.gameID))

        game.returnToStart()
        #expect(game.engine == nil)
    }

    @Test func keepPlayingAfterAWin() throws {
        let store = tempStore()
        let won = try anyWonGame()
        store.save(won, for: MatchThreeGame.gameID)
        let game = MatchThreeGame(store: store)
        game.loadSave()
        game.resumeSave()
        #expect(game.isOver)

        game.keepPlaying()
        let engine = try #require(game.engine)
        #expect(engine.isUnlimited)
        #expect(!game.isOver)
        #expect(engine.score == won.score)
        #expect(store.hasSave(for: MatchThreeGame.gameID))
    }

    @Test func keepPlayingDoesNothingAfterALoss() throws {
        let store = tempStore()
        var lost = MatchThreeEngine(difficulty: .hard, seed: 3)
        // Always taking the first legal move scores too little to win Hard.
        while !lost.isFinished { try lost.apply(try #require(lost.legalMoves().first)) }
        try #require(!lost.didWin)
        store.save(lost, for: MatchThreeGame.gameID)
        let game = MatchThreeGame(store: store)
        game.loadSave()
        game.resumeSave()
        game.keepPlaying()
        #expect(game.engine?.isUnlimited == false)
        #expect(game.isOver)
    }
}

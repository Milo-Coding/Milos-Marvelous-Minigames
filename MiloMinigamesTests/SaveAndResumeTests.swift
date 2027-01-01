import Foundation
import Testing
@testable import MiloMinigames

@MainActor
final class FakeClock {
    var date = Date(timeIntervalSinceReferenceDate: 0)
    func advance(_ seconds: TimeInterval) { date += seconds }
}

private func tempStore() -> SaveStore {
    SaveStore(directory: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString))
}

struct SaveStoreTests {
    @Test func roundTripsAndDeletes() {
        let store = tempStore()
        #expect(!store.hasSave(for: "x"))
        #expect(store.load([Int].self, for: "x") == nil)
        store.save([1, 2, 3], for: "x")
        #expect(store.hasSave(for: "x"))
        #expect(store.load([Int].self, for: "x") == [1, 2, 3])
        store.delete("x")
        #expect(!store.hasSave(for: "x"))
    }

    @Test func unreadableSaveIsDiscarded() {
        let store = tempStore()
        store.save("not an array", for: "x")
        #expect(store.load([Int].self, for: "x") == nil)
        #expect(!store.hasSave(for: "x"))
    }

    @Test func matchThreeResumesWithSameRandomFuture() throws {
        var original = MatchThreeEngine(level: 30, seed: 21)
        let data = try JSONEncoder().encode(original)
        var restored = try JSONDecoder().decode(MatchThreeEngine.self, from: data)
        #expect(restored == original)
        let m = try #require(original.legalMoves().first)
        try original.apply(m)
        try restored.apply(m)
        #expect(restored == original)
    }
}

@MainActor
struct SudokuPauseAndSaveTests {
    private func makeGame() async -> (SudokuGame, FakeClock, SaveStore) {
        let clock = FakeClock()
        let store = tempStore()
        let best = BestScores(defaults: UserDefaults(suiteName: UUID().uuidString)!)
        let game = SudokuGame(store: store, best: best, now: { clock.date })
        await game.newGame(.easy)
        return (game, clock, store)
    }

    @Test func pauseFreezesTimer() async {
        let (game, clock, _) = await makeGame()
        clock.advance(30)
        #expect(game.elapsed(at: clock.date) == 30)
        game.pause()
        #expect(game.isPaused)
        clock.advance(100)
        #expect(game.elapsed(at: clock.date) == 30)
        game.resume()
        clock.advance(5)
        #expect(game.elapsed(at: clock.date) == 35)
    }

    @Test func movesAreIgnoredWhilePaused() async throws {
        let (game, _, _) = await makeGame()
        let engine = try #require(game.engine)
        let cell = try #require(engine.givens.firstIndex(of: 0))
        game.selectedCell = cell
        game.pause()
        game.enter(engine.solution[cell])
        #expect(game.engine?.values[cell] == 0)
    }

    @Test func leavingAppAutoPausesAndResumesRunning() async throws {
        let (game, clock, store) = await makeGame()
        let engine = try #require(game.engine)
        let cell = try #require(engine.givens.firstIndex(of: 0))
        game.selectedCell = cell
        game.enter(engine.solution[cell])
        clock.advance(42)
        game.appDidLeave()
        #expect(game.isPaused)

        let reopened = SudokuGame(store: store, now: { clock.date })
        reopened.loadSave()
        let save = try #require(reopened.pendingSave)
        #expect(save.elapsed == 42)
        #expect(!save.pausedByUser)
        #expect(reopened.newGameNeedsConfirmation)
        reopened.resumeSave()
        #expect(!reopened.isPaused)
        #expect(reopened.engine?.values[cell] == engine.solution[cell])
        clock.advance(8)
        #expect(reopened.elapsed(at: clock.date) == 50)
    }

    @Test func userPauseSurvivesReopen() async throws {
        let (game, clock, store) = await makeGame()
        game.pause()
        game.appDidLeave()
        let reopened = SudokuGame(store: store, now: { clock.date })
        reopened.loadSave()
        reopened.resumeSave()
        #expect(reopened.isPaused)
    }

    @Test func untouchedGameNeedsNoConfirmation() async {
        let (game, _, _) = await makeGame()
        #expect(!game.newGameNeedsConfirmation)
    }

    @Test func solvingDeletesSave() async throws {
        let (game, clock, store) = await makeGame()
        clock.advance(65)
        #expect(store.hasSave(for: SudokuGame.gameID))
        let engine = try #require(game.engine)
        for i in 0..<81 where engine.givens[i] == 0 {
            game.selectedCell = i
            game.enter(engine.solution[i])
        }
        #expect(game.engine?.isFinished == true)
        #expect(!store.hasSave(for: SudokuGame.gameID))
        #expect(!game.canPause)
        #expect(game.isNewBest && game.bestTime(.easy) == 65 && game.bestTime(.expert) == nil)
    }
}

@MainActor
struct MatchThreeSaveTests {
    @Test func swapIsSavedRightAway() throws {
        let store = tempStore()
        let levels = LevelStore(defaults: UserDefaults(suiteName: UUID().uuidString)!)
        let game = MatchThreeGame(store: store, levels: levels)
        game.session.show(MatchThreeEngine(level: 1))
        game.showBoard()
        let move = try #require(game.session.engine?.legalMoves().first)
        game.swap(move.a, move.b)
        #expect(game.isAnimating)

        let reopened = MatchThreeGame(store: store, levels: levels)
        reopened.session.load()
        #expect(reopened.session.saved?.movesPlayed == 1)
        #expect(reopened.session.saved == game.session.engine)
    }
}

import Foundation
import Testing
@testable import MiloMinigames

/// The session every run game shares, tried with Stack Fall.
@MainActor
struct RunSessionTests {
    private func makeGame() throws -> (RunSession<StackFallEngine>, SaveStore, BestScores) {
        let store = SaveStore(directory: URL.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory))
        let best = BestScores(defaults: try #require(UserDefaults(suiteName: UUID().uuidString)))
        return (RunSession(gameID: "stackFall", store: store, best: best), store, best)
    }

    @Test func aFinishedRunSetsTheBestAndClearsTheSave() throws {
        let (session, store, best) = try makeGame()
        session.play(StackFallEngine(startLevel: 3, seed: 1))
        #expect(store.hasSave(for: "stackFall"))
        for _ in 0..<60 { session.change { $0.hardDrop() } }
        let engine = try #require(session.engine)
        #expect(engine.isFinished && session.isNewBest)
        #expect(best.best(for: "stackFall") == engine.score)
        #expect(!store.hasSave(for: "stackFall"))
        session.restart()
        #expect(session.engine?.startLevel == 3)
        #expect(session.engine?.hasStarted == false && !session.isNewBest)
    }

    @Test func aPausedRunCannotMoveAndCanBeResumedLater() throws {
        let (session, store, best) = try makeGame()
        session.play(StackFallEngine(startLevel: 1, seed: 1))
        session.change { $0.hardDrop() }
        session.pause()
        session.change { $0.hardDrop() }
        #expect(session.engine?.locked == 1)

        let later = RunSession<StackFallEngine>(gameID: "stackFall", store: store, best: best)
        later.load()
        #expect(later.engine == nil && later.saved?.locked == 1)
        later.resumeSave()
        #expect(later.engine?.locked == 1 && !later.isPaused)
    }

    @Test func theClockRunsOnlyWhileTheGameIsOnScreen() async throws {
        let (session, _, _) = try makeGame()
        var seconds = 0.0
        session.onTick = { seconds += $0 }
        session.play(StackFallEngine(startLevel: 1, seed: 1))
        try await Task.sleep(for: .milliseconds(60))
        #expect(seconds == 0)
        session.isOnScreen = true
        try await Task.sleep(for: .milliseconds(200))
        #expect(seconds > 0.02)
        session.pause()
        let stopped = seconds
        try await Task.sleep(for: .milliseconds(80))
        #expect(seconds == stopped)
    }
}

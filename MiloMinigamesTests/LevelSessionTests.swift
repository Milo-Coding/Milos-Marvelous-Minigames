import Foundation
import Testing
@testable import MiloMinigames

@MainActor
struct LevelSessionTests {
    /// Won by reaching 3; lost at -1 where that's allowed.
    struct Counter: LevelEngine {
        static let canLose = false
        let level: Int
        var n = 0
        init(level: Int) { self.level = level }
        var isWon: Bool { n >= 3 }
        var isLost: Bool { false }
        var hasStarted: Bool { n > 0 }
        var stars: Int { 2 }
    }

    private func session() -> LevelSession<Counter> {
        let name = "LevelSessionTests.\(UUID())"
        let folder = FileManager.default.temporaryDirectory.appending(path: name)
        return LevelSession(gameID: "counter", store: SaveStore(directory: folder), levels: LevelStore(defaults: UserDefaults(suiteName: name)!))
    }

    @Test func winningRecordsStarsAndClearsTheSave() {
        let s = session()
        s.show(Counter(level: 1))
        s.change { $0.n = 1 }
        s.showPath()
        #expect(s.saved?.n == 1)
        s.resumeSave()
        s.change { $0.n = 3 }
        #expect(s.progress.stars == [1: 2])
        #expect(s.change { $0.n = 9 } == nil, "a finished level can't change")
        s.showPath()
        #expect(s.saved == nil)
    }

    @Test func startingOverThreeTimesOffersASkip() {
        let s = session()
        s.show(Counter(level: 1))
        s.restart()
        #expect(s.progress.losses == 0, "an untouched board isn't a try")
        for _ in 0..<3 {
            #expect(!s.canSkip)
            s.change { $0.n = 1 }
            s.restart()
        }
        #expect(s.canSkip)
        s.showPath()
        s.skip()
        #expect(s.progress.newest == 2 && s.saved == nil)
    }

    @Test func pausingStopsMoves() {
        let s = session()
        s.show(Counter(level: 1))
        s.pause()
        s.change { $0.n = 1 }
        #expect(s.engine?.n == 0)
        s.resume()
        s.change { $0.n = 1 }
        #expect(s.engine?.n == 1)
    }
}

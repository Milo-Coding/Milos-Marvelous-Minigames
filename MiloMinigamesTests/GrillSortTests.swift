import Foundation
import Testing
@testable import MiloMinigames

struct GrillSortTests {
    typealias Engine = GrillSortEngine
    typealias Grill = GrillSortEngine.Grill
    typealias Spot = GrillSortEngine.Spot

    @Test func threeOfAKindClearsAndPlatesRefill() throws {
        var e = Engine(grills: [
            Grill(spots: [0, 0, nil], plates: [[1, 2, 2]], lockKey: nil),
            Grill(spots: [0, 1, 1], plates: [], lockKey: nil),
            Grill(spots: [2, nil, nil], plates: [], lockKey: nil),
        ])
        #expect(e.totalTriples == 3)
        try e.move(from: Spot(grill: 1, index: 0), toGrill: 0)
        #expect(e.cleared == 1)
        // Grill 0 emptied, so its plate came up.
        #expect(e.grills[0].spots == [1, 2, 2])
        #expect(e.grills[0].plates.isEmpty)
        #expect(e.lastClear == 0)
    }

    @Test func cannotMoveIntoFullOrLockedGrills() {
        let e = Engine(grills: [
            Grill(spots: [0, 1, 2], plates: [], lockKey: nil),
            Grill(spots: [0, 1, 2], plates: [], lockKey: nil),
            Grill(spots: [nil, nil, nil], plates: [[0, 1, 2]], lockKey: 0),
        ])
        #expect(!e.canMove(from: Spot(grill: 0, index: 0), toGrill: 1))
        #expect(!e.canMove(from: Spot(grill: 0, index: 0), toGrill: 2))
        #expect(!e.hasMove)
    }

    @Test func clearingTheKeyKindUnlocks() throws {
        var e = Engine(grills: [
            Grill(spots: [0, 0, nil], plates: [], lockKey: nil),
            Grill(spots: [0, 1, nil], plates: [], lockKey: nil),
            Grill(spots: [1, 1, nil], plates: [], lockKey: 0),
        ])
        try e.move(from: Spot(grill: 1, index: 0), toGrill: 0)
        #expect(e.grills[2].lockKey == nil)
        try e.move(from: Spot(grill: 1, index: 1), toGrill: 2)
        #expect(e.isWon)
    }

    @Test func undoAndShuffleAreOneUseEach() throws {
        var e = Engine(grills: [
            Grill(spots: [0, 1, nil], plates: [], lockKey: nil),
            Grill(spots: [1, 0, nil], plates: [], lockKey: nil),
            Grill(spots: [0, 1, nil], plates: [], lockKey: nil),
        ])
        let before = e.grills
        try e.move(from: Spot(grill: 0, index: 0), toGrill: 1)
        #expect(e.canUndo)
        e.undo()
        #expect(e.grills == before)
        #expect(!e.canUndo)
        e.shuffle()
        #expect(e.shufflesLeft == 0)
        #expect(!e.canShuffle)
        let counts = e.grills.flatMap { $0.spots.compactMap { $0 } }
        #expect(counts.count { $0 == 0 } + 3 * e.cleared >= 3)
    }

    @Test func timerEndsTheGame() {
        var e = Engine(grills: [Grill(spots: [0, 0, nil], plates: [], lockKey: nil),
                                Grill(spots: [0, nil, nil], plates: [], lockKey: nil)], seconds: 2)
        e.tick(1.5)
        #expect(!e.isFinished)
        e.tick(1)
        #expect(e.isOutOfTime)
        #expect(e.isFinished)
    }

    /// Every dealt board, at every difficulty, can be cleared.
    @Test(arguments: PuzzleDifficulty.allCases)
    func dealtBoardsAreSolvable(difficulty: PuzzleDifficulty) {
        let config = Engine.Config.of(difficulty)
        for seed in UInt64(1)...4 {
            let e = Engine(difficulty: difficulty, seed: seed)
            #expect(e.grills.count == config.grills)
            #expect(e.grills.count { $0.isLocked } == config.lockedGrills)
            #expect(e.grills.allSatisfy { $0.plates.count == config.plateDepth })
            // Each kind comes in whole sets of three.
            let items = e.grills.flatMap { $0.spots.compactMap { $0 } + $0.plates.flatMap { $0 } }
            #expect(items.count == 3 * e.totalTriples)
            #expect(Dictionary(grouping: items, by: { $0 }).values.allSatisfy { $0.count % 3 == 0 })
            var rng = SeededGenerator(seed: seed)
            #expect(Engine.isSolvable(e.grills, attempts: 12, rng: &rng))
        }
    }

    @Test func saveRoundTrips() throws {
        let e = Engine(difficulty: .medium, seed: 9)
        let data = try JSONEncoder().encode(e)
        #expect(try JSONDecoder().decode(Engine.self, from: data) == e)
    }

    @Test func restartDealsTheSameBoardWithFreshBoosters() throws {
        var e = Engine(difficulty: .easy, seed: 3)
        let start = e.grills
        let m = try #require(e.moves().first)
        try e.move(from: m.0, toGrill: m.1)
        e.shuffle()
        e.tick(30)
        e.restart()
        #expect(e.grills == start)
        #expect(e.shufflesLeft == 1)
        #expect(e.undosLeft == 1)
        #expect(e.timeLeft == Double(Engine.Config.of(.easy).seconds))
        #expect(!e.hasStarted)
    }
}

@MainActor
struct GrillSortGameTests {
    typealias Grill = GrillSortEngine.Grill
    typealias Spot = GrillSortEngine.Spot

    private func game(_ grills: [Grill]) -> GrillSortGame {
        let store = SaveStore(directory: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString))
        store.save(GrillSortEngine(grills: grills), for: GrillSortGame.gameID)
        let g = GrillSortGame(store: store)
        g.loadSave()
        g.resumeSave()
        return g
    }

    @Test func dropLandsOnTheSpotOrTheNearestFreeOne() {
        let g = game([
            Grill(spots: [0, 1, 2], plates: [], lockKey: nil),
            Grill(spots: [nil, 3, nil], plates: [], lockKey: nil),
            Grill(spots: [3, 3, nil], plates: [], lockKey: nil),
        ])
        // Spot 1 is taken; spot 2 is nearer than 0 when aiming at 2.
        #expect(g.drop(Spot(grill: 0, index: 2), onGrill: 1, near: 2))
        #expect(g.engine?.grills[1].spots == [nil, 3, 2])
        #expect(g.drop(Spot(grill: 0, index: 0), onGrill: 1, near: 0))
        #expect(g.engine?.grills[1].spots == [0, 3, 2])
    }

    @Test func dropOnAFullOrLockedGrillIsRefused() {
        let g = game([
            Grill(spots: [0, 1, 2], plates: [], lockKey: nil),
            Grill(spots: [0, 1, 2], plates: [], lockKey: nil),
            Grill(spots: [nil, nil, nil], plates: [[0, 1, 2]], lockKey: 0),
        ])
        #expect(!g.drop(Spot(grill: 0, index: 0), onGrill: 1, near: 0))
        #expect(!g.drop(Spot(grill: 0, index: 0), onGrill: 2, near: 0))
    }

    @Test func pausingStopsDragsAndBlocksNewOnes() {
        let g = game([
            Grill(spots: [0, 1, nil], plates: [], lockKey: nil),
            Grill(spots: [1, 0, nil], plates: [], lockKey: nil),
        ])
        let s = Spot(grill: 0, index: 0)
        g.dragChanged(s, start: .zero, location: CGPoint(x: 5, y: 5))
        #expect(g.drag?.spot == s)
        g.pause()
        #expect(g.isPaused)
        #expect(g.drag == nil)
        #expect(!g.canDrag(s))
        g.resume()
        #expect(g.canDrag(s))
    }
}

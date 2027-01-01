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

    @Test func undoIsFreeAndShuffleIsOneUse() throws {
        var e = Engine(grills: [
            Grill(spots: [0, 1, nil], plates: [], lockKey: nil),
            Grill(spots: [1, 0, nil], plates: [], lockKey: nil),
            Grill(spots: [0, 1, nil], plates: [], lockKey: nil),
        ])
        let before = e.grills
        try e.move(from: Spot(grill: 0, index: 0), toGrill: 1)
        try e.move(from: Spot(grill: 2, index: 0), toGrill: 0)
        e.undo()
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
        #expect(e.isLost)
        #expect(e.isFinished)
    }

    @Test func timeLeftEarnsStars() {
        var e = Engine(grills: [Grill(spots: [0, 0, nil], plates: [], lockKey: nil),
                                Grill(spots: [0, nil, nil], plates: [], lockKey: nil)], seconds: 100)
        e.tick(60)
        #expect(e.stars == 3)
        e.tick(20)
        #expect(e.stars == 2)
        e.tick(10)
        #expect(e.stars == 1)
    }

    /// Every level can be cleared, and always deals the same board.
    @Test(arguments: [1, 2, 3, 6, 7, 10, 20, 31, 45, 60, 75])
    func levelsAreSolvable(level: Int) {
        let config = Engine.Config.of(level)
        let e = Engine(level: level)
        #expect(e == Engine(level: level))
        #expect(e.grills.count == config.grills)
        #expect(e.grills.count { $0.isLocked } == config.lockedGrills)
        #expect(e.grills.allSatisfy { $0.plates.count == config.plateDepth })
        // Each kind comes in whole sets of three.
        let items = e.grills.flatMap { $0.spots.compactMap { $0 } + $0.plates.flatMap { $0 } }
        #expect(items.count == 3 * e.totalTriples)
        #expect(Dictionary(grouping: items, by: { $0 }).values.allSatisfy { $0.count % 3 == 0 })
        var rng = SeededGenerator(seed: 5)
        #expect(Engine.solutionLength(e.grills, attempts: 100, rng: &rng) != nil)
    }

    @Test func restartDealsTheSameBoardWithFullTime() throws {
        var e = Engine(level: 12)
        let fresh = e
        let m = try #require(e.moves().first)
        try e.move(from: m.0, toGrill: m.1)
        #expect(try JSONDecoder().decode(Engine.self, from: JSONEncoder().encode(e)) == e)
        e.shuffle()
        e.tick(20)
        let again = e.restarted()
        #expect(again.grills == fresh.grills)
        #expect(again.timeLeft == fresh.seconds)
        #expect(again.canShuffle)
        #expect(!again.hasStarted)
    }
}

@MainActor
struct GrillSortGameTests {
    typealias Grill = GrillSortEngine.Grill
    typealias Spot = GrillSortEngine.Spot

    private func game(_ grills: [Grill]) -> GrillSortGame {
        let store = SaveStore(directory: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString))
        let g = GrillSortGame(store: store, levels: LevelStore(defaults: UserDefaults(suiteName: UUID().uuidString)!))
        g.session.show(GrillSortEngine(grills: grills))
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
        #expect(g.session.engine?.grills[1].spots == [nil, 3, 2])
        #expect(g.drop(Spot(grill: 0, index: 0), onGrill: 1, near: 0))
        #expect(g.session.engine?.grills[1].spots == [0, 3, 2])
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
        g.session.pause()
        g.letGo()
        #expect(g.session.isPaused)
        #expect(g.drag == nil)
        #expect(!g.canDrag(s))
        g.session.resume()
        #expect(g.canDrag(s))
    }
}

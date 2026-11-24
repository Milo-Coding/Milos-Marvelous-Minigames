import Foundation
import Testing
@testable import MiloMinigames

struct AntArtTests {
    typealias Engine = AntArtEngine
    typealias Stack = AntArtEngine.Stack

    /// A 3x3 Picture: a ring of color 0 around a single 1 in the middle.
    private let ring: [Int?] = [0, 0, 0, 0, 1, 0, 0, 0, 0]

    @Test func onlyExposedPixelsCanBeTaken() {
        var e = Engine(size: 3, target: ring, lanes: [[Stack(color: 1, count: 1)], [Stack(color: 0, count: 8)]])
        #expect(!e.isExposed(4))
        #expect(!e.canWork(1))
        e.tap(0)
        // The middle is covered, so its Ant waits.
        #expect(e.step().isEmpty)
        e.tap(1)
        let takes = e.step()
        #expect(takes.count == 1)
        #expect(takes[0].color == 0)
        // Once an edge pixel next to the middle is gone, the middle's Ant gets it.
        var steps = 0
        while !e.isExposed(4), steps < 8 { e.step(); steps += 1 }
        #expect(e.isExposed(4))
        #expect(e.step().contains { $0.pixel == 4 && $0.color == 1 })
    }

    @Test func stacksCountDownAndFreeTheirSpot() {
        var e = Engine(size: 3, target: ring, lanes: [[Stack(color: 0, count: 8), Stack(color: 1, count: 1)]])
        #expect(e.tap(0) == 0)
        #expect(e.waiting[0] == Stack(color: 0, count: 8))
        for left in (0..<8).reversed() {
            #expect(e.step().count == 1)
            #expect(e.waiting[0]?.count == (left == 0 ? nil : left))
        }
        #expect(e.waiting[0] == nil)
        #expect(e.tap(0) == 0)
        e.step()
        #expect(e.isWon)
    }

    @Test func eachSpotSendsAnAntPerStep() {
        let t: [Int?] = [0, 1, 0, 1]
        var e = Engine(size: 2, target: t, lanes: [[Stack(color: 0, count: 2)], [Stack(color: 1, count: 2)]])
        e.tap(0)
        e.tap(1)
        #expect(e.step().count == 2)
        #expect(e.step().count == 2)
        #expect(e.isWon)
    }

    @Test func fullWaitingAreaThatCantReachItsColorsLoses() {
        // A 4x4 of color 0 with color 1 buried in the middle 2x2.
        let t: [Int?] = (0..<16).map { [5, 6, 9, 10].contains($0) ? 1 : 0 }
        let lanes = [[Stack(color: 1, count: 1), Stack(color: 1, count: 1), Stack(color: 1, count: 1)],
                     [Stack(color: 1, count: 1), Stack(color: 1, count: 1)], [Stack(color: 0, count: 12)]]
        var e = Engine(size: 4, target: t, lanes: lanes)
        for _ in 0..<3 { e.tap(0) }
        #expect(!e.isLost)
        for _ in 0..<2 { e.tap(1) }
        #expect(e.isLost)
        #expect(!e.canTap(2))
    }

    @Test func peelDepthCountsLayersFromTheOutside() {
        let t: [Int?] = (0..<25).map { _ in 0 }
        let d = Engine.peelDepth(target: t, size: 5)
        #expect(d[0] == 0)
        #expect(d[6] == 1)
        #expect(d[12] == 2)
    }

    @Test(arguments: PuzzleDifficulty.allCases)
    func dealtGamesAreSolvable(difficulty: PuzzleDifficulty) {
        let c = Engine.Config.of(difficulty)
        for seed in UInt64(1)...2 {
            let e = Engine(difficulty: difficulty, seed: seed)
            #expect(e.size == c.size)
            #expect(e.palette.count <= c.colors)
            #expect(e.lanes.count == Engine.laneCount)
            // Each color's counters add up to its pixels.
            for color in e.palette.indices {
                let counted = e.lanes.joined().filter { $0.color == color }.reduce(0) { $0 + $1.count }
                #expect(counted == e.target.count { $0 == color })
            }
            #expect(e.lanes.joined().allSatisfy { $0.count <= 30 })
            #expect(e.pixelsLeft > c.size * c.size / 4, "picture of \(e.subject) is nearly empty")
            #expect(e.solvedGreedily())
        }
    }

    @Test func saveRoundTrips() throws {
        var e = Engine(difficulty: .easy, seed: 2)
        e.tap(0)
        e.step()
        #expect(try JSONDecoder().decode(Engine.self, from: JSONEncoder().encode(e)) == e)
    }
}

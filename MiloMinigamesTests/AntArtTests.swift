import Foundation
import Testing
@testable import MiloMinigames

struct AntArtTests {
    typealias Engine = AntArtEngine

    /// A 2x2 Picture: bottom row colors 0,1; top row 1,1.
    private let target: [Int?] = [1, 1, 0, 1]

    @Test func picturesFillFromTheBottomRow() {
        let e = Engine(size: 2, target: target, stacks: [[1, 1, 0], [1]])
        #expect(e.currentRow == 1)
        #expect(e.slot(for: 0) == 2)
        #expect(e.slot(for: 1) == 3)
    }

    @Test func cubesTheRowCantUseWait() {
        // Stack 0's top run is two 1s: one fills the bottom row, one waits;
        // once the bottom row is done the waiting cube moves up.
        var e = Engine(size: 2, target: target, stacks: [[0, 1, 1], [1]])
        let trips = e.tap(0)
        #expect(trips.count == 2)
        #expect(trips[0].to == .picture(3))
        #expect(trips[1].to == .waiting(0))
        #expect(e.waiting[0] == 1)
        e.tap(0) // the 0 completes the bottom row; the waiting 1 moves in
        #expect(e.currentRow == 0)
        #expect(e.waiting.allSatisfy { $0 == nil })
        #expect(e.filled.count { $0 } == 3)
        e.tap(1)
        #expect(e.isWon)
    }

    @Test func fullWaitingAreaWithNothingUsableLoses() {
        // Bottom row needs color 0, but it's buried under six 1s.
        let size = 3
        let t: [Int?] = [nil, nil, nil, 1, 1, 1, 0, 1, 1]
        var e = Engine(size: size, target: t, stacks: [[0, 1, 1, 1, 1, 1, 1, 1, 1]])
        e.tap(0)
        // Two 1s fill the bottom row, five wait, and the next 1 has nowhere to go.
        #expect(e.waiting.allSatisfy { $0 == 1 })
        #expect(e.stacks[0] == [0, 1])
        #expect(e.isLost)
    }

    @Test(arguments: PuzzleDifficulty.allCases)
    func dealtGamesAreSolvable(difficulty: PuzzleDifficulty) {
        let c = Engine.Config.of(difficulty)
        for seed in UInt64(1)...3 {
            let e = Engine(difficulty: difficulty, seed: seed)
            #expect(e.size == c.size)
            #expect(e.palette.count <= c.colors)
            #expect(e.stacks.count == c.stacks)
            // One Cube per pixel, color for color.
            let cubes = e.stacks.flatMap { $0 }.sorted()
            #expect(cubes == e.target.compactMap { $0 }.sorted())
            #expect(e.cubesLeft > c.size * 2, "picture of \(e.subject) is nearly empty")
            #expect(e.solvedGreedily())
        }
    }

    @Test func unscrambledDealsCanAlwaysBeFinished() {
        // With no scramble every Stack's top is needed soonest, so any
        // sequence of legal taps wins.
        var rng = SeededGenerator(seed: 4)
        let t: [Int?] = (0..<64).map { _ in Int.random(in: 0..<4, using: &rng) }
        var e = Engine(difficulty: .easy, subject: "?", size: 8, palette: [], target: t, stackCount: 5, scramble: 0, seed: 7)
        while !e.isFinished {
            let options = e.stacks.indices.filter(e.canTap)
            e.tap(options.randomElement(using: &rng)!)
        }
        #expect(e.isWon)
    }

    @Test func saveRoundTrips() throws {
        let e = Engine(difficulty: .easy, seed: 2)
        #expect(try JSONDecoder().decode(Engine.self, from: JSONEncoder().encode(e)) == e)
    }
}

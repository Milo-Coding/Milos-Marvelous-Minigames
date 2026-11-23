import Foundation
import Testing
@testable import MiloMinigames

struct JamBusterTests {
    typealias Engine = JamBusterEngine
    typealias Vehicle = JamBusterEngine.Vehicle

    private func car(_ id: Int, _ row: Int, _ col: Int, _ dir: Engine.Direction, length: Int = 2) -> Vehicle {
        Vehicle(id: id, row: row, col: col, length: length, direction: dir, paint: 0)
    }

    @Test func clearPathEscapes() {
        var e = Engine(size: 4, vehicles: [car(0, 0, 0, .right), car(1, 2, 0, .down)])
        #expect(e.tap(0) == .escaped)
        #expect(e.vehicles.map(\.id) == [1])
        #expect(e.hearts == 3)
    }

    @Test func blockedPathBumpsAndCostsAHeart() {
        // Car 0 faces right along row 1; car 1 sits across row 1 at column 3.
        var e = Engine(size: 4, vehicles: [car(0, 1, 0, .right), car(1, 0, 3, .down)])
        #expect(e.blocker(of: e.vehicles[0])?.id == 1)
        #expect(e.tap(0) == .bumped(into: 1))
        #expect(e.hearts == 2)
        #expect(e.vehicles.count == 2)
        // Once car 1 is gone, car 0 gets out.
        #expect(e.tap(1) == .escaped)
        #expect(e.tap(0) == .escaped)
        #expect(e.isWon)
    }

    @Test func threeBumpsLose() {
        var e = Engine(size: 4, vehicles: [car(0, 1, 0, .right), car(1, 0, 3, .down)])
        for _ in 0..<3 { e.tap(0) }
        #expect(e.isLost)
        #expect(e.tap(1) == .ignored)
    }

    @Test func faceToFaceIsUnsolvable() {
        let e = Engine(size: 6, vehicles: [car(0, 2, 0, .right), car(1, 2, 5, .left)])
        #expect(!e.isSolvable)
    }

    @Test(arguments: PuzzleDifficulty.allCases)
    func dealtBoardsAreSolvableAndFull(difficulty: PuzzleDifficulty) {
        let c = Engine.Config.of(difficulty)
        for seed in UInt64(1)...5 {
            let e = Engine(difficulty: difficulty, seed: seed)
            #expect(e.size == c.size)
            #expect(e.isSolvable)
            #expect(e.vehicles.count >= c.vehicles * 8 / 10, "only \(e.vehicles.count) vehicles")
            // No overlaps, all on the board.
            let cells = e.vehicles.flatMap { $0.cells.map { $0.row * e.size + $0.col } }
            #expect(Set(cells).count == cells.count)
            #expect(cells.allSatisfy { (0..<(e.size * e.size)).contains($0) })
        }
    }

    @Test func saveRoundTrips() throws {
        let e = Engine(difficulty: .hard, seed: 3)
        #expect(try JSONDecoder().decode(Engine.self, from: JSONEncoder().encode(e)) == e)
    }
}

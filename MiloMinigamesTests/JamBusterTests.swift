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

    @Test(arguments: [1, 2, 4, 5, 10, 17, 30, 45, 60, 61, 100, 500])
    func dealtBoardsAreSolvableAndFull(level: Int) {
        let c = Engine.Config.of(level: level)
        let e = Engine(level: level)
        #expect(e.size == c.size)
        #expect(e.isSolvable)
        #expect(e.freeCount >= 1)
        #expect(e.vehicles.count >= c.vehicles * 8 / 10, "only \(e.vehicles.count) of \(c.vehicles) vehicles")
        // No overlaps, all on the board.
        let cells = e.vehicles.flatMap { $0.cells.map { $0.row * e.size + $0.col } }
        #expect(Set(cells).count == cells.count)
        #expect(cells.allSatisfy { (0..<(e.size * e.size)).contains($0) })
        #expect(e == Engine(level: level), "a level is always the same board")
    }

    @Test func levelsStartSmallAndClimb() {
        let first = Engine.Config.of(level: 1), last = Engine.Config.of(level: 61)
        #expect(first.size == 5 && first.trucks == 0 && first.hearts == 3)
        #expect(last.size == 10 && last.vehicles == 32)
        #expect(Engine.Config.of(level: 500) == Engine.Config.of(level: 65))
    }

    @Test func aBoardHasFewerFreeVehiclesLaterOn() {
        func freeShare(_ levels: ClosedRange<Int>) -> Double {
            let boards = levels.map { Engine(level: $0) }
            return Double(boards.map(\.freeCount).reduce(0, +)) / Double(boards.map(\.total).reduce(0, +))
        }
        #expect(freeShare(50...59) < freeShare(1...10) * 0.8)
    }

    @Test func challengesGiveOneHeart() {
        var e = Engine(level: 5)
        #expect(e.hearts == 1)
        let stuck = e.vehicles.first { e.blocker(of: $0) != nil }!
        e.tap(stuck.id)
        #expect(e.isLost)
    }

    @Test func starsCountHeartsLeft() {
        func won(bumps: Int) -> Engine {
            var e = Engine(size: 4, vehicles: [car(0, 1, 0, .right), car(1, 0, 3, .down)])
            for _ in 0..<bumps { e.tap(0) }
            e.tap(1); e.tap(0)
            return e
        }
        #expect((0...2).map { won(bumps: $0).stars } == [3, 2, 1])
        #expect(won(bumps: 3).stars == 0)
    }

    @Test func saveRoundTrips() throws {
        let e = Engine(level: 33)
        #expect(try JSONDecoder().decode(Engine.self, from: JSONEncoder().encode(e)) == e)
    }
}

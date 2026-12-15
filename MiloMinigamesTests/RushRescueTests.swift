import Foundation
import Testing
@testable import MiloMinigames

struct RushRescueTests {
    typealias Engine = RushRescueEngine
    typealias Vehicle = RushRescueEngine.Vehicle

    private func car(_ id: Int, _ row: Int, _ col: Int, _ dir: Engine.Direction, color: Int = 0, length: Int = 2) -> Vehicle {
        Vehicle(id: id, row: row, col: col, length: length, direction: dir, color: color)
    }

    @Test func clearPathParksInFirstFreeBay() {
        var e = Engine(size: 4, bays: 2, vehicles: [car(0, 0, 0, .right), car(1, 2, 0, .down, color: 1)], line: [0, 0, 0, 0, 1, 1, 1, 1])
        #expect(e.tap(0) == .escaped(bay: 0))
        #expect(e.vehicles.map(\.id) == [1])
        #expect(e.bays[0]?.vehicle.id == 0)
        #expect(e.hearts == 3)
    }

    @Test func blockedPathBumpsAndCostsAHeart() {
        var e = Engine(size: 4, bays: 2, vehicles: [car(0, 1, 0, .right), car(1, 0, 3, .down)], line: Array(repeating: 0, count: 8))
        #expect(e.tap(0) == .bumped(into: 1))
        #expect(e.hearts == 2)
        #expect(e.bays.allSatisfy { $0 == nil })
    }

    @Test func threeBumpsLose() {
        var e = Engine(size: 4, bays: 2, vehicles: [car(0, 1, 0, .right), car(1, 0, 3, .down)], line: Array(repeating: 0, count: 8))
        for _ in 0..<3 { e.tap(0) }
        #expect(e.isLost)
        #expect(e.tap(1) == .ignored)
    }

    @Test func passengersBoardAndAFullVehicleLeaves() {
        var e = Engine(size: 4, bays: 1, vehicles: [car(0, 0, 0, .right)], line: [0, 0, 0, 0])
        #expect(!e.canBoard)
        e.tap(0)
        for i in 0..<3 {
            let b = e.board()
            #expect(b == .init(bay: 0, color: 0, departed: false))
            #expect(e.bays[0]?.aboard == i + 1)
        }
        #expect(e.board() == .init(bay: 0, color: 0, departed: true))
        #expect(e.bays[0] == nil)
        #expect(e.rescued == 4)
        #expect(e.isWon)
    }

    @Test func frontPassengerStallsWithoutItsColor() {
        var e = Engine(size: 4, bays: 2, vehicles: [car(0, 0, 0, .right), car(1, 2, 0, .right, color: 1)], line: [1, 0, 0, 0, 0, 1, 1, 1])
        e.tap(0)
        #expect(e.board() == nil)
        #expect(!e.isLost)
        e.tap(1)
        #expect(e.board()?.color == 1)
        #expect(e.board()?.bay == 0)
    }

    @Test func boardsTheEarliestParkedOfItsColor() {
        var e = Engine(size: 4, bays: 3, vehicles: [car(0, 0, 0, .right), car(1, 1, 0, .right), car(2, 2, 0, .right)],
                       line: Array(repeating: 0, count: 12))
        e.tap(1)
        e.tap(0)
        e.tap(2)
        #expect(e.boardingBay == 0) // car 1 parked first, in Bay 0
        e.settle()
        #expect(e.isWon)
    }

    @Test func fullBaysMakeAFreeVehicleWiggle() {
        var e = Engine(size: 4, bays: 1, vehicles: [car(0, 0, 0, .right), car(1, 2, 0, .right, color: 1)], line: [0, 0, 0, 0, 1, 1, 1, 1])
        e.tap(0)
        #expect(e.tap(1) == .noBay)
        #expect(e.hearts == 3)
        #expect(e.vehicles.map(\.id) == [1])
        #expect(!e.isLost) // the front Passenger can still board
    }

    @Test func fullBaysThatCantTakeTheFrontPassengerLose() {
        var e = Engine(size: 4, bays: 1, vehicles: [car(0, 0, 0, .right), car(1, 2, 0, .right, color: 1)], line: [1, 1, 1, 1, 0, 0, 0, 0])
        e.tap(0)
        #expect(e.isStuck)
        #expect(e.isLost)
        #expect(e.tap(1) == .ignored)
    }

    @Test func restartDealsTheSameBoard() {
        var e = Engine(difficulty: .medium, seed: 7)
        let fresh = e
        e.tap(e.vehicles[0].id)
        e.settle()
        e.restart()
        #expect(e == fresh)
    }

    @Test(arguments: PuzzleDifficulty.allCases)
    func dealtBoardsAreSolvable(difficulty: PuzzleDifficulty) {
        let c = Engine.Config.of(difficulty)
        for seed in UInt64(1)...20 {
            let e = Engine(difficulty: difficulty, seed: seed)
            #expect(e.size == c.size)
            #expect(e.bays.count == c.bays)
            #expect(e.vehicles.count >= c.vehicles * 7 / 10, "only \(e.vehicles.count) vehicles")
            #expect(Set(e.vehicles.map(\.color)) == Set(0..<c.colors))
            // Each color's Passengers exactly fill that color's seats.
            for color in 0..<c.colors {
                let seats = e.vehicles.filter { $0.color == color }.map(\.seats).reduce(0, +)
                #expect(e.line.count { $0 == color } == seats)
            }
            // No overlaps, all on the board.
            let cells = e.vehicles.flatMap { $0.cells.map { $0.row * e.size + $0.col } }
            #expect(Set(cells).count == cells.count)
            #expect(cells.allSatisfy { (0..<(e.size * e.size)).contains($0) })
            #expect(Self.solve(e), "seed \(seed) has no winning order")
        }
    }

    @Test func sameSeedSameBoard() {
        #expect(Engine(difficulty: .hard, seed: 42) == Engine(difficulty: .hard, seed: 42))
    }

    @Test func saveRoundTrips() throws {
        var e = Engine(difficulty: .hard, seed: 3)
        e.tap(e.vehicles[0].id)
        #expect(try JSONDecoder().decode(Engine.self, from: JSONEncoder().encode(e)) == e)
    }

    /// Depth-first search over taps of free Vehicles, boarding eagerly.
    private static func solve(_ start: Engine) -> Bool {
        var seen = Set<[Int]>()
        func go(_ e: Engine) -> Bool {
            if e.isWon { return true }
            if e.isLost { return false }
            let key = e.vehicles.map(\.id).sorted() + [-1] + e.bays.map { $0.map { ($0.vehicle.id * 100 + $0.aboard) * 100 + $0.order } ?? -1 }
            guard seen.insert(key).inserted else { return false }
            for v in e.vehicles where e.blocker(of: v) == nil {
                var next = e
                guard case .escaped = next.tap(v.id) else { continue }
                next.settle()
                if go(next) { return true }
            }
            return false
        }
        var e = start
        e.settle()
        return go(e)
    }
}

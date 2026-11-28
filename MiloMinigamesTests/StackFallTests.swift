import Foundation
import Testing
@testable import MiloMinigames

struct StackFallTests {
    typealias Engine = StackFallEngine
    typealias Kind = Engine.Kind

    @Test func everyBagHoldsAllSevenPieces() {
        let e = Engine(difficulty: .easy, seed: 4)
        let seen = [e.active.kind] + e.queue
        #expect(seen.count >= 14)
        #expect(Set(seen[0..<7]).count == 7)
        #expect(Set(seen[7..<14]).count == 7)
    }

    @Test func turnsAreClockwiseQuarterTurns() {
        let t = Kind.t
        #expect(Set(t.cells(rotation: 1)) == Set([(0, 1), (1, 1), (2, 1), (1, 2)].map { Engine.Cell(row: $0.0, col: $0.1) }))
        for k in Kind.allCases {
            #expect(Set(k.cells(rotation: 4)) == Set(k.spawnCells))
        }
    }

    @Test func piecesStayInsideTheWell() {
        var e = Engine(well: [], next: [.o])
        for _ in 0..<10 { e.move(by: -1) }
        #expect(e.active.cells.map(\.col).min() == 0)
        let moved = e.move(by: -1)
        #expect(!moved)
    }

    @Test func aBlockedTurnShiftsOffTheWall() {
        var e = Engine(well: [], next: [.i])
        e.rotate()                        // upright I
        for _ in 0..<10 { e.move(by: 1) } // against the right wall
        #expect(e.active.cells.map(\.col).max() == 9)
        let turned = e.rotate()      // flat again, shifted left to fit
        #expect(turned)
        #expect(e.active.cells.allSatisfy { (0..<10).contains($0.col) })
    }

    @Test func hardDropLandsOnTheGhostForTwoPointsARow() throws {
        var e = Engine(well: [], next: [.o, .t])
        let ghost = e.ghost
        let rows = ghost.row - e.active.row
        e.hardDrop()
        #expect(e.score == 2 * rows)
        #expect(e.grid[19][4] == .o && e.grid[18][5] == .o)
        #expect(e.active.kind == .t)
    }

    @Test func softDropScoresAPointARow() {
        var e = Engine(well: [], next: [.o])
        let a = e.softDrop(), b = e.softDrop()
        #expect(a && b)
        #expect(e.score == 2)
    }

    @Test func fullRowsClearAndScoreByLevel() throws {
        // Two bottom rows full except the two middle columns.
        let well = ["XXXX..XXXX", "XXXX..XXXX"]
        var e = Engine(well: well, next: [.o, .t])
        let dropped = e.hardDrop()
        let clear = try #require(dropped)
        #expect(clear.rows == [18, 19])
        #expect(clear.points == 300)
        #expect(e.lines == 2)
        #expect(e.grid.joined().allSatisfy { $0 == nil })
    }

    @Test func fourRowsAtOnceAreWorthTheMost() throws {
        let well = Array(repeating: "XXXXXXXXX.", count: 4)
        var e = Engine(well: well, next: [.i, .t], difficulty: .medium)
        e.rotate()
        for _ in 0..<10 { e.move(by: 1) }
        let dropped = e.hardDrop()
        let clear = try #require(dropped)
        #expect(clear.rows.count == 4)
        #expect(clear.points == 800 * 5)
    }

    @Test func gravityPullsThePieceDownOverTime() {
        var e = Engine(well: [], next: [.o])
        let start = e.active.row
        e.tick(Engine.fallInterval(level: 1) * 3 + 0.01)
        #expect(e.active.row == start + 3)
    }

    @Test func aLandedPieceLocksAfterTheWait() {
        var e = Engine(well: [], next: [.o, .t])
        while e.softDrop() {}
        e.tick(Engine.lockDelay * 0.6)
        #expect(e.locked == 0)
        e.tick(Engine.lockDelay * 0.6)
        #expect(e.locked == 1)
        #expect(e.active.kind == .t)
    }

    @Test func movingALandedPieceRestartsTheWaitButNotForever() {
        var e = Engine(well: [], next: [.o, .t])
        while e.softDrop() {}
        for i in 0..<Engine.maxLockResets {
            e.tick(Engine.lockDelay * 0.8)
            e.move(by: i % 2 == 0 ? 1 : -1)
        }
        #expect(e.locked == 0)
        e.tick(Engine.lockDelay * 0.8)
        e.move(by: 1)
        e.tick(Engine.lockDelay * 0.3)
        #expect(e.locked == 1)
    }

    @Test func holdSwapsOncePerPiece() {
        var e = Engine(well: [], next: [.t, .s, .z])
        let first = e.holdPiece()
        #expect(first)
        #expect(e.hold == .t && e.active.kind == .s)
        let again = e.holdPiece()
        #expect(!again)
        e.hardDrop()
        #expect(e.active.kind == .z)
        let next = e.holdPiece()
        #expect(next)
        #expect(e.hold == .z && e.active.kind == .t)
    }

    @Test func theGameEndsWhenAPieceCannotAppear() {
        // Top row empty; every row below is blocked around the spawn point.
        let well = [".........."] + Array(repeating: "XXXX.XXXXX", count: 19)
        var e = Engine(well: well, next: [.o, .t])
        #expect(e.isOver)
        let moved = e.move(by: 1)
        #expect(!moved)
        e = Engine(well: [], next: [.o])
        #expect(!e.isOver)
    }

    @Test func speedRisesWithLevel() {
        #expect(Engine.fallInterval(level: 1) == 1)
        #expect(abs(Engine.fallInterval(level: 15) - 0.05) < 0.001)
        #expect(Engine.fallInterval(level: 30) == 0.05)
        #expect(Engine.fallInterval(level: 5) > Engine.fallInterval(level: 10))
        #expect(Engine(difficulty: .hard, seed: 1).level == 10)
    }

    @Test func resumesWithTheSameFuture() throws {
        var original = Engine(difficulty: .medium, seed: 12)
        original.move(by: -2)
        original.tick(0.4)
        var restored = try JSONDecoder().decode(Engine.self, from: JSONEncoder().encode(original))
        #expect(restored == original)
        for _ in 0..<5 {
            original.hardDrop()
            restored.hardDrop()
        }
        #expect(restored == original)
    }
}

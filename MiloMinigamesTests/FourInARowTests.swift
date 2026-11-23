import Foundation
import Testing
@testable import MiloMinigames

struct FourInARowTests {
    typealias Engine = FourInARowEngine

    private func play(_ moves: [Int]) throws -> Engine {
        var e = Engine()
        for m in moves { try e.apply(m) }
        return e
    }

    @Test func discsStackFromTheBottom() throws {
        let e = try play([3, 3])
        #expect(e.cells[Engine.index(row: 5, col: 3)] == 0)
        #expect(e.cells[Engine.index(row: 4, col: 3)] == 1)
        #expect(e.landingRow(3) == 3)
        #expect(e.lastCell == Engine.index(row: 4, col: 3))
    }

    @Test func fullColumnIsRejected() throws {
        var e = try play([0, 0, 0, 0, 0, 0])
        #expect(!e.legalMoves().contains(0))
        #expect(throws: Engine.MoveError.columnFull) { try e.apply(0) }
        #expect(throws: Engine.MoveError.outOfRange) { try e.apply(7) }
    }

    @Test func fourAcrossDownAndDiagonalWin() throws {
        let across = try play([0, 0, 1, 1, 2, 2, 3])
        #expect(across.winner == 0)
        #expect(across.winningCells?.count == 4)
        let down = try play([0, 1, 0, 1, 0, 1, 0])
        #expect(down.winner == 0)
        // Seat 0 builds a rising diagonal from (row 5, col 0) to (row 2, col 3).
        let diagonal = try play([0, 1, 1, 2, 2, 3, 2, 3, 3, 6, 3])
        #expect(diagonal.winner == 0)
        #expect(diagonal.isFinished)
        #expect(diagonal.legalMoves().isEmpty)
    }

    @Test(arguments: [AILevel.easy, .medium, .hard])
    func everyLevelTakesAWin(level: AILevel) throws {
        let e = try play([0, 6, 1, 6, 2]) // seat 1 to move; seat 0 threatens col 3
        var threat = e
        try threat.apply(5) // seat 1 wastes a move; now seat 0 can win at 3
        #expect(FourInARowAI.move(in: threat, level: level, seed: 1) == 3)
    }

    @Test(arguments: [AILevel.medium, .hard])
    func blocksAThree(level: AILevel) throws {
        let e = try play([0, 6, 1, 6, 2]) // seat 0 has cols 0-2 on the bottom row
        #expect(FourInARowAI.move(in: e, level: level, seed: 1) == 3)
    }

    /// Hard (second) beats Easy (first) in most games.
    @Test func hardBeatsEasy() throws {
        var hardWins = 0
        for seed in UInt64(0)..<6 {
            var e = Engine()
            while !e.isFinished {
                let level: AILevel = e.currentPlayer == 0 ? .easy : .hard
                try e.apply(FourInARowAI.move(in: e, level: level, seed: seed &+ UInt64(e.discCount)))
            }
            if e.winner == 1 { hardWins += 1 }
        }
        #expect(hardWins >= 5)
    }

    @Test func hardAnswersQuicklyOnAnEmptyBoard() {
        let start = ContinuousClock.now
        _ = FourInARowAI.move(in: Engine(), level: .hard, seed: 3)
        #expect(ContinuousClock.now - start < .seconds(3))
    }
}

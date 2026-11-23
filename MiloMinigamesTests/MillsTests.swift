import Foundation
import Testing
@testable import MiloMinigames

struct MillsTests {
    typealias Engine = MillsEngine
    typealias Move = MillsEngine.Move

    private func board(_ pieces: [Int: Int]) -> [Int?] {
        (0..<24).map { pieces[$0] }
    }

    @Test func geometryIsConsistent() {
        #expect(Engine.mills.count == 16)
        #expect(Engine.millsThrough.allSatisfy { $0.count == 2 })
        // Corners have 2 neighbors, edge midpoints 3 or 4.
        #expect(Engine.neighbors[0] == [1, 9])
        #expect(Engine.neighbors[4] == [1, 3, 5, 7])
        #expect(Engine.neighbors.allSatisfy { (2...4).contains($0.count) })
    }

    @Test func placingThenMovingPhase() throws {
        var e = Engine()
        #expect(e.legalMoves().count == 24)
        try e.apply(Move(to: 0))
        #expect(e.inHand == [8, 9])
        #expect(e.currentPlayer == 1)
        #expect(throws: Engine.MoveError.illegal) { try e.apply(Move(to: 0)) }
        #expect(throws: Engine.MoveError.illegal) { try e.apply(Move(from: 0, to: 1)) }
    }

    @Test func formingAMillRequiresARemoval() throws {
        var e = Engine(points: board([0: 0, 1: 0, 9: 1, 10: 1]), inHand: [5, 5], currentPlayer: 0)
        #expect(e.formsMill(from: nil, to: 2, seat: 0))
        #expect(throws: Engine.MoveError.illegal) { try e.apply(Move(to: 2)) }
        let removals = e.legalMoves().filter { $0.to == 2 }.compactMap(\.remove)
        #expect(Set(removals) == [9, 10])
        try e.apply(Move(to: 2, remove: 9))
        #expect(e.points[9] == nil)
        #expect(e.points[2] == 0)
    }

    @Test func piecesInAMillAreSafeUnlessAllAre() {
        // Seat 1 has a mill on 21-22-23 and a loose piece on 9.
        let e = Engine(points: board([21: 1, 22: 1, 23: 1, 9: 1]), inHand: [0, 0], currentPlayer: 0)
        #expect(e.removable(by: 0) == [9])
        let all = Engine(points: board([21: 1, 22: 1, 23: 1]), inHand: [0, 0], currentPlayer: 0)
        #expect(all.removable(by: 0) == [21, 22, 23])
    }

    @Test func movingStepsAlongLinesAndFliesAtThree() {
        let four = Engine(points: board([0: 0, 4: 0, 13: 0, 23: 0, 9: 1, 10: 1, 11: 1, 20: 1]), inHand: [0, 0], currentPlayer: 0)
        #expect(Set(four.destinations(from: 0, seat: 0)) == [1])
        let three = Engine(points: board([0: 0, 4: 0, 13: 0, 9: 1, 10: 1, 11: 1, 20: 1]), inHand: [0, 0], currentPlayer: 0)
        #expect(three.canFly(0))
        #expect(three.destinations(from: 0, seat: 0).count == 24 - 7)
    }

    @Test func downToTwoPiecesLoses() throws {
        // Seat 0 has 3 pieces, so it flies 5 -> 2 to close 0-1-2.
        var e = Engine(points: board([0: 0, 1: 0, 5: 0, 9: 1, 10: 1, 16: 1]), inHand: [0, 0], currentPlayer: 0)
        try e.apply(Move(from: 5, to: 2, remove: 16))
        #expect(e.winner == 0)
        #expect(e.isFinished)
    }

    @Test func noLegalMoveLoses() throws {
        // Seat 1 (0, 2, 6, 23) is hemmed in except for 0 -> 9; seat 0 fills 9.
        var e = Engine(points: board([0: 1, 2: 1, 6: 1, 23: 1,
                                      1: 0, 14: 0, 21: 0, 22: 0, 7: 0, 11: 0, 10: 0, 3: 0, 4: 0]),
                       inHand: [0, 0], currentPlayer: 0)
        #expect(!e.formsMill(from: 10, to: 9, seat: 0))
        try e.apply(Move(from: 10, to: 9))
        #expect(e.plainMoves(for: 1).isEmpty)
        #expect(e.winner == 0)
    }

    @Test func quietGamesEndInADraw() throws {
        // Both sides shuffle one piece back and forth without forming a mill.
        var e = Engine(points: board([0: 0, 8: 0, 12: 0, 17: 0, 23: 1, 18: 1, 15: 1, 16: 1]), inHand: [0, 0], currentPlayer: 0)
        var out = true
        while !e.isFinished {
            let m = e.currentPlayer == 0
                ? (out ? Move(from: 0, to: 1) : Move(from: 1, to: 0))
                : (out ? Move(from: 23, to: 22) : Move(from: 22, to: 23))
            try e.apply(m)
            if e.currentPlayer == 0 { out.toggle() }
        }
        #expect(e.isDraw)
        #expect(e.moveCount == Engine.quietMoveLimit)
    }

    @Test(arguments: [AILevel.easy, .medium, .hard])
    func aiAlwaysPlaysLegalMoves(level: AILevel) throws {
        var e = Engine()
        var turns = 0
        while !e.isFinished && turns < 30 {
            let m = MillsAI.move(in: e, level: level, seed: UInt64(turns))
            #expect(e.legalMoves().contains(m))
            try e.apply(m)
            turns += 1
        }
    }

    @Test func mediumTakesAMill() {
        let e = Engine(points: board([0: 0, 1: 0, 9: 1, 10: 1]), inHand: [5, 5], currentPlayer: 0)
        #expect(MillsAI.move(in: e, level: .medium, seed: 1).to == 2)
    }

    @Test func hardBeatsEasy() throws {
        var hardWins = 0
        for seed in UInt64(0)..<2 {
            var e = Engine()
            while !e.isFinished {
                let level: AILevel = e.currentPlayer == 0 ? .easy : .hard
                try e.apply(MillsAI.move(in: e, level: level, seed: seed &+ UInt64(e.moveCount)))
            }
            if e.winner == 1 { hardWins += 1 }
        }
        #expect(hardWins == 2)
    }
}

import Foundation
import Testing
@testable import MiloMinigames

struct PaintSortTests {
    typealias Engine = PaintSortEngine

    @Test func poursTheWholeTopRunAsFarAsItFits() throws {
        var e = Engine(vials: [[0, 1, 1, 1], [0, 1], []])
        #expect(try e.pour(from: 0, to: 1) == 2)
        #expect(e.vials[0] == [0, 1])
        #expect(e.vials[1] == [0, 1, 1, 1])
    }

    @Test func onlyOntoMatchingPaintOrAnEmptyVial() {
        let e = Engine(vials: [[0, 1], [1, 0], [0, 0, 0, 1], []])
        #expect(!e.canPour(from: 0, to: 1))  // 1 onto 0
        #expect(e.canPour(from: 0, to: 2) == false) // full
        #expect(e.canPour(from: 0, to: 3))
        #expect(e.canPour(from: 2, to: 0))
        #expect(!e.canPour(from: 3, to: 0))  // nothing to pour
        #expect(!e.canPour(from: 1, to: 1))
    }

    @Test func sortingEveryColorWins() throws {
        var e = Engine(vials: [[0, 0, 0, 1], [1, 1, 1, 0], []])
        try e.pour(from: 0, to: 2)
        try e.pour(from: 1, to: 0)
        try e.pour(from: 2, to: 1)
        #expect(e.isWon)
        #expect(e.isFinished)
    }

    @Test func undoIsUnlimitedAndRestartGoesBackToTheDeal() throws {
        let start: [[Int]] = [[0, 0, 0, 1], [1, 1, 1, 0], []]
        var e = Engine(vials: start)
        try e.pour(from: 0, to: 2)
        try e.pour(from: 1, to: 0)
        e.undo()
        e.undo()
        #expect(e.vials == start)
        #expect(!e.canUndo)
        try e.pour(from: 1, to: 2)
        e.restart()
        #expect(e.vials == start)
        #expect(!e.hasStarted)
    }

    @Test func noPourLeftIsStuck() {
        let e = Engine(vials: [[0, 1, 0, 1], [1, 0, 1, 0]])
        #expect(e.isStuck)
        #expect(!e.isFinished)
    }

    @Test(arguments: PuzzleDifficulty.allCases)
    func dealtBoardsAreSolvable(difficulty: PuzzleDifficulty) throws {
        let c = Engine.Config.of(difficulty)
        for seed in UInt64(1)...3 {
            var e = Engine(difficulty: difficulty, seed: seed)
            #expect(e.vials.count == c.colors + c.emptyVials)
            #expect(e.colorCount == c.colors)
            #expect(!e.isWon)
            let steps = try #require(Engine.solution(for: e.vials))
            for (f, t) in steps { try e.pour(from: f, to: t) }
            #expect(e.isWon)
        }
    }

    @Test func saveRoundTrips() throws {
        var e = Engine(difficulty: .medium, seed: 5)
        let move = try #require(e.vials.indices.flatMap { f in e.vials.indices.map { (f, $0) } }.first { e.canPour(from: $0.0, to: $0.1) })
        try e.pour(from: move.0, to: move.1)
        #expect(try JSONDecoder().decode(Engine.self, from: JSONEncoder().encode(e)) == e)
    }
}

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
        e = e.restarted()
        #expect(e.vials == start)
        #expect(!e.hasStarted)
    }

    @Test func noPourLeftIsStuck() {
        let e = Engine(vials: [[0, 1, 0, 1], [1, 0, 1, 0]])
        #expect(e.isStuck)
        #expect(!e.isFinished)
    }

    @Test func undonePoursStillCount() throws {
        var e = Engine(vials: [[0, 0, 0, 1], [1, 1, 1, 0], []], par: 3)
        #expect(e.stars == 3)
        for _ in 0..<5 {
            try e.pour(from: 0, to: 2)
            e.undo()
        }
        #expect(e.moveCount == 5)
        #expect(e.stars == 2)
    }

    @Test func hiddenLayersShowAtTheTopAndStayShown() throws {
        var e = Engine(vials: [[1, 0, 0, 1], [1, 1, 1], []], hidden: [3, 0, 0])
        #expect(e.hidden[0] == 3)
        try e.pour(from: 0, to: 1)
        #expect(e.hidden[0] == 1, "both layers of the new top color show")
        e.undo()
        #expect(e.hidden[0] == 1)
        #expect(e.restarted().hidden[0] == 3)
    }

    @Test(arguments: Array(1...30) + [35, 40, 47, 50, 59, 60, 75])
    func levelsAreSolvable(level: Int) throws {
        let c = Engine.Config.of(level: level)
        var e = Engine(level: level)
        #expect(e.vials.count == c.colors + c.emptyVials)
        #expect(e.colorCount == c.colors)
        #expect(e == Engine(level: level))
        let steps = try #require(Engine.solution(for: e.vials))
        #expect(steps.count == e.par)
        for (f, t) in steps { try e.pour(from: f, to: t) }
        #expect(e.isWon && e.stars == 3)
        #expect(e.hidden.allSatisfy { $0 == 0 })
    }

    @Test func saveRoundTrips() throws {
        var e = Engine(level: 20)
        let move = try #require(e.vials.indices.flatMap { f in e.vials.indices.map { (f, $0) } }.first { e.canPour(from: $0.0, to: $0.1) })
        try e.pour(from: move.0, to: move.1)
        #expect(try JSONDecoder().decode(Engine.self, from: JSONEncoder().encode(e)) == e)
    }
}

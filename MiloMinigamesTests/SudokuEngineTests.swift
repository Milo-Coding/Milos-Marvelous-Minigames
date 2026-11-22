import Testing
@testable import MiloMinigames

struct SudokuEngineTests {
    @Test(arguments: SudokuDifficulty.allCases)
    func generatedPuzzleHasUniqueSolution(difficulty: SudokuDifficulty) {
        let e = SudokuEngine.generate(difficulty: difficulty, seed: 7)
        #expect(SudokuSolver.countSolutions(e.givens, limit: 2) == 1)
        let clues = e.givens.filter { $0 != 0 }.count
        #expect(clues >= difficulty.targetClues)
        #expect(clues <= difficulty.targetClues + 6)
        for i in 0..<81 where e.givens[i] != 0 { #expect(e.givens[i] == e.solution[i]) }
    }

    @Test func solutionIsValid() {
        let e = SudokuEngine.generate(difficulty: .easy, seed: 3)
        for i in 0..<81 {
            #expect((1...9).contains(e.solution[i]))
            #expect(!SudokuEngine.peers[i].contains { e.solution[$0] == e.solution[i] })
        }
    }

    @Test func sameSeedSamePuzzle() {
        #expect(SudokuEngine.generate(difficulty: .medium, seed: 99) == SudokuEngine.generate(difficulty: .medium, seed: 99))
    }

    @Test func peersHaveTwentyCells() {
        #expect(SudokuEngine.peers.allSatisfy { $0.count == 20 })
    }

    @Test func rejectsEditingGivenCell() throws {
        var e = SudokuEngine.generate(difficulty: .easy, seed: 1)
        let given = try #require(e.givens.firstIndex { $0 != 0 })
        #expect(throws: SudokuEngine.MoveError.givenCell) { try e.apply(.place(cell: given, digit: 1)) }
    }

    @Test func wrongPlacementCountsMistake() throws {
        var e = SudokuEngine.generate(difficulty: .easy, seed: 1)
        let cell = try #require(e.givens.firstIndex(of: 0))
        let wrong = e.solution[cell] % 9 + 1
        try e.apply(.place(cell: cell, digit: wrong))
        #expect(e.mistakes == 1)
        #expect(e.values[cell] == wrong)
    }

    @Test func notesOnlyOnEmptyCells() throws {
        var e = SudokuEngine.generate(difficulty: .easy, seed: 1)
        let cell = try #require(e.givens.firstIndex(of: 0))
        try e.apply(.toggleNote(cell: cell, digit: 4))
        #expect(e.notes[cell] == [4])
        try e.apply(.place(cell: cell, digit: e.solution[cell]))
        #expect(e.notes[cell].isEmpty)
        #expect(throws: SudokuEngine.MoveError.cellFilled) { try e.apply(.toggleNote(cell: cell, digit: 4)) }
    }

    @Test func fillingSolutionFinishesGame() throws {
        var e = SudokuEngine.generate(difficulty: .hard, seed: 5)
        for i in 0..<81 where e.givens[i] == 0 {
            #expect(!e.isFinished)
            try e.apply(.place(cell: i, digit: e.solution[i]))
        }
        #expect(e.isFinished)
        #expect(e.mistakes == 0)
        #expect(e.legalMoves().isEmpty)
        #expect(throws: SudokuEngine.MoveError.gameFinished) { try e.apply(.clear(cell: 0)) }
    }
}

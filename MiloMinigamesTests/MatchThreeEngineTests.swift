import Testing
@testable import MiloMinigames

struct MatchThreeEngineTests {
    typealias Engine = MatchThreeEngine
    typealias Gem = MatchThreeEngine.Gem

    private func board(_ rows: [String]) -> [Gem?] {
        rows.joined().enumerated().map { i, ch in ch == "." ? nil : Gem(id: i, kind: Int(String(ch))!) }
    }

    @Test(arguments: 0..<20)
    func newBoardIsStableAndPlayable(seed: Int) {
        let e = Engine(difficulty: .medium, seed: UInt64(seed))
        #expect(e.board.count == 64)
        #expect(Engine.matches(in: e.board).isEmpty)
        #expect(!e.legalMoves().isEmpty)
        #expect(Set(e.board.map(\.id)).count == 64)
    }

    @Test func sameSeedSameGame() throws {
        var a = Engine(difficulty: .easy, seed: 11)
        var b = Engine(difficulty: .easy, seed: 11)
        #expect(a == b)
        let m = try #require(a.legalMoves().first)
        try a.apply(m)
        try b.apply(m)
        #expect(a == b)
    }

    @Test func findsHorizontalAndVerticalRuns() {
        let cells = board([
            "11102345",
            "23450123",
            "20123450",
            "21234501",
            "34501234",
            "45012345",
            "50123450",
            "01234501",
        ])
        let m = Engine.matches(in: cells)
        #expect(m.isSuperset(of: [0, 1, 2]))
        #expect(m.isSuperset(of: [8, 16, 24]))
        #expect(!m.contains(3))
    }

    @Test func emptyCellsBreakRuns() {
        var cells = board(Array(repeating: "01234501", count: 8))
        cells[8] = nil
        #expect(!Engine.matches(in: cells).contains(0))
    }

    @Test func rejectsIllegalSwaps() throws {
        var e = Engine(difficulty: .easy, seed: 2)
        #expect(throws: Engine.MoveError.notAdjacent) { try e.apply(.init(0, 2)) }
        #expect(throws: Engine.MoveError.outOfRange) { try e.apply(.init(63, 64)) }
        let legal = Set(e.legalMoves())
        let bad = try #require((0..<63).lazy.map { Engine.Move($0, $0 + 1) }.first {
            Engine.areAdjacent($0.a, $0.b) && !legal.contains($0)
        })
        let before = e
        #expect(throws: Engine.MoveError.noMatch) { try e.apply(bad) }
        #expect(e == before)
    }

    @Test func legalMoveScoresAndUsesAMove() throws {
        var e = Engine(difficulty: .easy, seed: 3)
        let m = try #require(e.legalMoves().first)
        let steps = try e.applyRecordingSteps(m)
        #expect(e.score >= 30)
        #expect(e.movesLeft == MatchThreeDifficulty.easy.moves - 1)
        #expect(steps.first?.kind == .swap)
        #expect(steps.contains { $0.kind == .clear })
        #expect(Engine.matches(in: e.board).isEmpty)
        #expect(steps.last?.board.allSatisfy { $0 != nil } == true)
    }

    @Test func gameEndsWhenMovesRunOut() throws {
        var e = Engine(difficulty: .hard, seed: 4)
        var played = 0
        while !e.isFinished {
            let m = try #require(e.legalMoves().first)
            try e.apply(m)
            played += 1
            #expect(!e.legalMoves().isEmpty || e.isFinished)
        }
        #expect(played <= MatchThreeDifficulty.hard.moves)
        #expect(e.didWin || e.movesLeft == 0)
        #expect(e.legalMoves().isEmpty)
        #expect(throws: Engine.MoveError.gameFinished) { try e.apply(.init(0, 1)) }
    }
}

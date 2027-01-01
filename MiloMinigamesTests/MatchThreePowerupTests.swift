import Foundation
import Testing
@testable import MiloMinigames

struct MatchThreePowerupTests {
    typealias Engine = MatchThreeEngine
    typealias Gem = MatchThreeEngine.Gem

    private let config = Engine.Config(kinds: 6, goals: [.score(100_000)], moves: 30)

    /// A full board with no matches; tests overwrite cells to set up a case.
    private func baseBoard() -> [Gem] {
        (0..<64).map { i in
            let r = i / 8, c = i % 8
            return Gem(id: i, kind: (c + 2 * r + (r >= 3 ? 1 : 0)) % 6)
        }
    }

    private func with(_ changes: [Int: (kind: Int, special: Engine.Special?)]) -> [Gem] {
        var b = baseBoard()
        for (i, g) in changes { b[i] = Gem(id: i, kind: g.kind, special: g.special) }
        return b
    }

    private func kind(_ k: Int) -> (kind: Int, special: Engine.Special?) { (k, nil) }

    @Test func baseBoardHasNoMatches() {
        #expect(Engine.matches(in: baseBoard()).isEmpty)
    }

    @Test func fourAcrossMakesRowClearerOnSwappedCell() {
        let cells = with([1: kind(0), 2: kind(0), 3: kind(0)])
        let result = Engine.resolve(cells, forced: [], fired: [], swapped: [2])
        #expect(result.created == [2: .rowClearer])
        #expect(result.cleared == [0, 1, 3])
    }

    @Test func fourDownMakesColumnClearerInTheMiddle() {
        let cells = with([8: kind(0), 16: kind(0), 24: kind(0)])
        let result = Engine.resolve(cells, forced: [], fired: [], swapped: [])
        #expect(result.created.values.first == .columnClearer)
        #expect(result.created.count == 1)
        #expect(result.cleared.count == 3)
    }

    @Test func lShapeMakesBombAtTheCorner() {
        let cells = with([1: kind(0), 2: kind(0), 8: kind(0), 16: kind(0)])
        let result = Engine.resolve(cells, forced: [], fired: [], swapped: [])
        #expect(result.created == [0: .bomb])
        #expect(result.cleared == [1, 2, 8, 16])
    }

    @Test func fiveInALineMakesColorClearer() {
        let cells = with([1: kind(0), 2: kind(0), 3: kind(0), 4: kind(0)])
        let result = Engine.resolve(cells, forced: [], fired: [], swapped: [3])
        #expect(result.created == [3: .colorClearer])
        #expect(result.cleared == [0, 1, 2, 4])
    }

    @Test func matchedRowClearerClearsItsRow() {
        // Column match through cell 18, which is a row clearer.
        let cells = with([10: kind(0), 18: (0, .rowClearer), 26: kind(0)])
        let result = Engine.resolve(cells, forced: [], fired: [], swapped: [])
        #expect(result.cleared.isSuperset(of: Set(16..<24)))
        #expect(result.cleared.isSuperset(of: [10, 26]))
        #expect(result.created.isEmpty)
    }

    @Test func blastsSetOffOtherPowerups() {
        // The row clearer at 18 hits a bomb at 21, which clears 3x3 around it.
        let cells = with([10: kind(0), 18: (0, .rowClearer), 26: kind(0), 21: (3, .bomb)])
        let result = Engine.resolve(cells, forced: [], fired: [], swapped: [])
        #expect(result.cleared.isSuperset(of: [12, 13, 14, 28, 29, 30]))
    }

    @Test func colorClearerSwapClearsThatKind() throws {
        let board = with([0: (0, .colorClearer)])
        var e = Engine(config: config, board: board)
        #expect(e.legalMoves().contains(.init(0, 1)))
        #expect(e.legalMoves().contains(.init(0, 8)))
        let targetKind = board[1].kind
        let expected = board.count { $0.kind == targetKind && $0.special == nil } + 1
        let steps = try e.applyRecordingSteps(.init(0, 1))
        let firstClear = try #require(steps.first { $0.kind == .clear })
        #expect(firstClear.board.count { $0 == nil } == expected)
        #expect(firstClear.board.compactMap { $0 }.allSatisfy { $0.kind != targetKind || $0.special != nil })
        #expect(e.score >= expected * Engine.pointsPerGem)
    }

    @Test func swappingTwoPowerupsFiresBoth() throws {
        let board = with([0: (0, .rowClearer), 1: (1, .columnClearer)])
        var e = Engine(config: config, board: board)
        #expect(e.legalMoves().contains(.init(0, 1)))
        let steps = try e.applyRecordingSteps(.init(0, 1))
        let firstClear = try #require(steps.first { $0.kind == .clear })
        // After the swap the column clearer sits at 0 and the row clearer at 1:
        // row 0 plus column 0.
        let cleared = Set(firstClear.board.indices.filter { firstClear.board[$0] == nil })
        #expect(cleared == Set(0..<8).union(stride(from: 0, to: 64, by: 8)))
    }

    @Test func plainSwapNextToNothingIsStillRejected() {
        var e = Engine(config: config, board: baseBoard())
        #expect(throws: Engine.MoveError.noMatch) { try e.apply(.init(0, 1)) }
    }

    @Test func cascadeNumbersCountUp() throws {
        for seed in 0..<30 {
            var e = Engine(level: 0, seed: UInt64(seed))
            let steps = try e.applyRecordingSteps(try #require(e.legalMoves().first))
            let clears = steps.filter { $0.kind == .clear }.map(\.cascade)
            #expect(clears == Array(1...clears.count))
        }
    }

    @Test func gemsFromOldSavesLoadWithoutPowerups() throws {
        let gem = try JSONDecoder().decode(Gem.self, from: Data(#"{"id":3,"kind":2}"#.utf8))
        #expect(gem == Gem(id: 3, kind: 2))
        #expect(gem.special == nil)
    }

    @Test(arguments: 0..<10)
    func powerupGamesStayPlayable(seed: Int) throws {
        var e = Engine(level: 59, seed: UInt64(seed))
        while !e.isFinished {
            // Prefer powerup swaps so specials actually get exercised.
            let moves = e.legalMoves()
            let cells = e.board.map(Optional.some)
            let m = moves.first { Engine.isPowerupSwap(cells, $0.a, $0.b) } ?? moves.last!
            try e.apply(m)
            #expect(Engine.matches(in: e.board.map(Optional.some)).isEmpty)
            #expect(Set(e.board.map(\.id)).count == 64)
        }
    }
}

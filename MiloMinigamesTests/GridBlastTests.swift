import Foundation
import Testing
@testable import MiloMinigames

struct GridBlastTests {
    typealias Engine = GridBlastEngine
    typealias Cell = Engine.Cell

    static let dot = Engine.Piece(["X"], color: 0)
    static let line3 = Engine.Piece(["XXX"], color: 2)
    static let square3 = Engine.Piece(["XXX", "XXX", "XXX"], color: 6)

    @Test func everyFamilyHasItsDistinctTurns() {
        let counts = Dictionary(uniqueKeysWithValues: Engine.families.map { ($0.name, $0.turns.count) })
        #expect(counts["dot"] == 1)
        #expect(counts["line4"] == 2)
        #expect(counts["square2"] == 1)
        #expect(counts["smallL"] == 4)
        #expect(counts["bigL"] == 4)
        #expect(counts["T"] == 4)
        #expect(counts["S"] == 2)
    }

    @Test func placingScoresOnePointPerCell() throws {
        var e = Engine(grid: [], tray: [Self.line3, Self.dot, Self.dot])
        let r = try e.place(0, at: Cell(row: 2, col: 3))
        #expect(r.points == 3 && e.score == 3)
        #expect(e.isFilled(Cell(row: 2, col: 5)))
        #expect(e.tray[0] == nil)
        #expect(e.streak == 0)
    }

    @Test func piecesMustFitOnEmptyCellsInsideTheGrid() {
        var e = Engine(grid: ["...X"], tray: [Self.line3, nil, nil])
        #expect(!e.fits(Self.line3, at: Cell(row: 0, col: 1)))
        #expect(!e.fits(Self.line3, at: Cell(row: 0, col: 6)))
        #expect(e.fits(Self.line3, at: Cell(row: 0, col: 0)))
        #expect(throws: Engine.PlaceError.doesNotFit) { try e.place(0, at: Cell(row: 0, col: 2)) }
        #expect(throws: Engine.PlaceError.noPiece) { try e.place(1, at: Cell(row: 0, col: 0)) }
    }

    @Test func fullRowsAndColumnsClearTogether() throws {
        // Row 0 and column 0 each miss only the corner.
        let rows = [".XXXXXXX"] + Array(repeating: "X.......", count: 7)
        var e = Engine(grid: rows, tray: [Self.dot, Self.dot, Self.dot])
        #expect(e.wouldClear(Self.dot, at: Cell(row: 0, col: 0)) == ([0], [0]))
        let r = try e.place(0, at: Cell(row: 0, col: 0))
        #expect(r.rows == [0] && r.cols == [0])
        #expect(r.cleared.count == 15)
        #expect(r.points == 1 + 10 * 2 * 2)
        #expect(e.grid.joined().allSatisfy { $0 == nil })
        #expect(e.linesCleared == 2)
    }

    @Test func streakMultipliesConsecutiveClearsAndResetsOnAMiss() throws {
        let rows = [".XXXXXXX", ".XXXXXXX"]
        var e = Engine(grid: rows, tray: [Self.dot, Self.dot, Self.dot])
        #expect(try e.place(0, at: Cell(row: 0, col: 0)).points == 1 + 10)
        #expect(try e.place(1, at: Cell(row: 1, col: 0)).points == 1 + 10 * 2)
        #expect(e.streak == 2)
        #expect(try e.place(2, at: Cell(row: 5, col: 5)).points == 1)
        #expect(e.streak == 0)
    }

    @Test func aNewTrayIsDealtOnceAllThreeArePlaced() throws {
        var e = Engine(grid: [], tray: [Self.dot, Self.dot, Self.dot])
        try e.place(0, at: Cell(row: 0, col: 0))
        try e.place(1, at: Cell(row: 0, col: 2))
        #expect(e.tray.compactMap { $0 }.count == 1)
        try e.place(2, at: Cell(row: 0, col: 4))
        #expect(e.tray.allSatisfy { $0 != nil })
    }

    @Test func theGameEndsWhenNothingInTheTrayFits() {
        let checker = (0..<8).map { r in String((0..<8).map { ($0 + r) % 2 == 0 ? "X" : "." }) }
        let e = Engine(grid: checker, tray: [Self.line3, Self.square3, nil])
        #expect(e.isOver)
        let f = Engine(grid: checker, tray: [Self.line3, Self.dot, nil])
        #expect(!f.isOver)
    }

    /// Saves from Easy and Hard had another mix of pieces.
    @Test func onlyOldMediumSavesLoad() throws {
        let data = String(decoding: try JSONEncoder().encode(Engine(seed: 1)), as: UTF8.self)
        #expect((try? JSONDecoder().decode(Engine.self, from: Data(data.utf8))) != nil)
        let hard = data.replacingOccurrences(of: "\"medium\"", with: "\"hard\"")
        #expect(hard != data)
        #expect((try? JSONDecoder().decode(Engine.self, from: Data(hard.utf8))) == nil)
    }

    @Test func sameSeedDealsTheSameTrays() {
        #expect(Engine(seed: 9) == Engine(seed: 9))
    }

    @Test func resumesWithTheSameFutureTrays() throws {
        var original = Engine(seed: 33)
        var restored = try JSONDecoder().decode(Engine.self, from: JSONEncoder().encode(original))
        #expect(restored == original)
        for _ in 0..<6 {
            guard let (i, at) = firstMove(original) else { break }
            try original.place(i, at: at)
            try restored.place(i, at: at)
        }
        #expect(restored == original)
    }

    private func firstMove(_ e: Engine) -> (Int, Cell)? {
        for (i, p) in e.tray.enumerated() {
            guard let p else { continue }
            for r in 0..<8 { for c in 0..<8 where e.fits(p, at: Cell(row: r, col: c)) { return (i, Cell(row: r, col: c)) } }
        }
        return nil
    }
}

struct BestScoresTests {
    @Test func recordsOnlyHigherScoresPerDifficulty() throws {
        let defaults = try #require(UserDefaults(suiteName: UUID().uuidString))
        let best = BestScores(defaults: defaults)
        #expect(best.best(for: "g", "easy") == 0)
        #expect(best.record(50, for: "g", "easy"))
        #expect(!best.record(40, for: "g", "easy"))
        #expect(best.best(for: "g", "easy") == 50)
        #expect(best.best(for: "g", "hard") == 0)
    }

    @Test func oldBestsBecomeOne() throws {
        let defaults = try #require(UserDefaults(suiteName: UUID().uuidString))
        let best = BestScores(defaults: defaults)
        best.record(50, for: "g", "easy")
        best.record(30, for: "g", "medium")
        best.record(70, for: "h", "hard")
        best.keepOne(for: "g", of: ["medium"])
        best.keepOne(for: "h")
        #expect(best.best(for: "g") == 30 && best.best(for: "h") == 70)
        #expect(best.best(for: "g", "easy") == 0)
        best.keepOne(for: "h")
        #expect(best.best(for: "h") == 70)
    }
}

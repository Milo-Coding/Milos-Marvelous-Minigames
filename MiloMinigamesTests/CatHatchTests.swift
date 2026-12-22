import Foundation
import Testing
@testable import MiloMinigames

struct CatHatchTests {
    typealias Engine = CatHatchEngine
    typealias Cell = CatHatchEngine.Cell

    private let domino = [Cell(0, 0), Cell(0, 1)]

    private func block(_ id: Int, _ row: Int, _ col: Int, color: Int = 0, room: Int = 1, shape: [Cell]? = nil) -> Engine.Block {
        Engine.Block(id: id, color: color, shape: shape ?? domino, row: row, col: col, room: room)
    }

    private func cat(_ id: Int, _ row: Int, _ col: Int, color: Int = 0) -> Engine.Cat {
        Engine.Cat(id: id, color: color, cell: Cell(row, col))
    }

    @Test func slidesIntoEmptyCells() {
        var e = Engine(size: 4, board: .init(blocks: [block(0, 0, 0)], cats: [cat(0, 3, 3)]))
        #expect(e.slide(0, .down) == .moved(dropped: [], emptied: false))
        #expect(e.block(0)?.row == 1)
        #expect(e.slide(0, .up) == .moved(dropped: [], emptied: false))
        #expect(e.slide(0, .up) == .blocked)
        #expect(e.slide(0, .left) == .blocked)
    }

    @Test func swallowsACatOfItsColorAndEmpties() {
        var e = Engine(size: 4, board: .init(blocks: [block(0, 0, 0)], cats: [cat(0, 0, 2)]))
        #expect(e.slide(0, .right) == .moved(dropped: [0], emptied: true))
        #expect(e.blocks.isEmpty)
        #expect(e.isWon)
    }

    @Test func aCatOfAnotherColorIsAWall() {
        var e = Engine(size: 4, board: .init(blocks: [block(0, 0, 0)], cats: [cat(0, 0, 2, color: 1)]))
        #expect(e.slide(0, .right) == .blocked)
    }

    @Test func aFullBlockCantTakeMore() {
        let tall = [Cell(0, 0), Cell(1, 0)]
        var e = Engine(size: 4, board: .init(blocks: [block(0, 0, 0, room: 1, shape: tall), block(1, 3, 3, room: 1)], cats: [cat(0, 0, 1), cat(1, 1, 1)]))
        // Sliding right would take two Cats but there's room for one.
        #expect(e.slide(0, .right) == .blocked)
    }

    @Test func wallsAndBlocksBlock() {
        var e = Engine(size: 4, walls: [Cell(1, 0)], board: .init(blocks: [block(0, 0, 0), block(1, 0, 2)], cats: [cat(0, 3, 3)]))
        #expect(e.slide(0, .right) == .blocked)
        #expect(e.slide(0, .down) == .blocked)
    }

    @Test func undoTakesBackAWholeDrag() {
        var e = Engine(size: 5, board: .init(blocks: [block(0, 0, 0)], cats: [cat(0, 4, 4)]))
        let before = e.board
        e.slide(0, .down)
        e.slide(0, .down)
        e.markUndoPoint(before)
        #expect(e.canUndo)
        e.undo()
        #expect(e.board == before)
        #expect(!e.canUndo)
    }

    @Test func runningOutOfTimeLoses() {
        var e = Engine(size: 4, board: .init(blocks: [block(0, 0, 0)], cats: [cat(0, 3, 3)]), seconds: 2)
        e.tick(1.5)
        #expect(!e.isFinished)
        e.tick(1)
        #expect(e.isOutOfTime)
        #expect(e.slide(0, .down) == .blocked)
    }

    @Test func restartBringsBackTheBoardAndTime() {
        var e = Engine(size: 4, board: .init(blocks: [block(0, 0, 0)], cats: [cat(0, 0, 2)]), seconds: 60)
        let start = e.board
        e.tick(10)
        e.slide(0, .right)
        e.restart()
        #expect(e.board == start)
        #expect(e.timeLeft == 60)
        #expect(!e.hasStarted)
    }

    @Test(arguments: PuzzleDifficulty.allCases, UInt64(1)...25)
    func dealtBoardsAreSolvable(_ difficulty: PuzzleDifficulty, seed: UInt64) {
        let config = Engine.Config.of(difficulty)
        var rng = SeededGenerator(seed: seed)
        var dealt: (walls: Set<Cell>, board: Engine.Board, solution: [Engine.Move])?
        while dealt == nil { dealt = Engine.deal(config, rng: &rng) }
        let d = dealt!
        #expect(d.board.blocks.count == config.blocks)
        #expect(d.board.cats.count >= config.minCats)
        #expect(Set(d.board.blocks.map(\.color)).count == config.colors)
        // Every Cat has a Block of its color with room, and no Cat sits on a Block or Wall.
        for color in 0..<config.colors {
            let cats = d.board.cats.count { $0.color == color }
            let room = d.board.blocks.filter { $0.color == color }.reduce(0) { $0 + $1.room }
            #expect(cats == room)
        }
        // Cats start away from Blocks of their color, and past Easy something must be moved aside.
        let near = d.board.cats.filter { cat in
            d.board.blocks.filter { $0.color == cat.color }.flatMap(\.cells)
                .contains { abs($0.row - cat.cell.row) + abs($0.col - cat.cell.col) < config.apart }
        }
        #expect(Double(near.count) <= Double(d.board.cats.count) * config.nearShare)
        if config.clearing {
            #expect(Engine.needsClearing(size: config.size, walls: d.walls, board: d.board))
        }
        let covered = Set(d.board.blocks.flatMap(\.cells)).union(d.walls)
        #expect(d.board.cats.allSatisfy { !covered.contains($0.cell) })
        var e = Engine(size: config.size, walls: d.walls, board: d.board)
        for move in d.solution where e.block(move.block) != nil {
            #expect(e.slide(move.block, move.direction) != .blocked)
        }
        #expect(e.isWon, "seed \(seed) on \(difficulty)")
    }

    @Test func needsClearingWhenBlocksShutEachOtherIn() {
        // A corridor: each Block's Cat is behind the other Block.
        let wall = Set((0..<4).flatMap { [Cell(1, $0), Cell(2, $0), Cell(3, $0)] })
        let one = [Cell(0, 0)]
        let blocks = [block(0, 0, 1, shape: one), block(1, 0, 2, color: 1, shape: one)]
        let shutIn = Engine.Board(blocks: blocks, cats: [cat(0, 0, 3), cat(1, 0, 0, color: 1)])
        #expect(Engine.needsClearing(size: 4, walls: wall, board: shutIn))
        let open = Engine.Board(blocks: blocks, cats: [cat(0, 0, 0), cat(1, 0, 3, color: 1)])
        #expect(!Engine.needsClearing(size: 4, walls: wall, board: open))
    }

    @Test func sameSeedSameBoard() {
        #expect(Engine(difficulty: .hard, seed: 7) == Engine(difficulty: .hard, seed: 7))
    }

    @Test func survivesASaveRoundTrip() throws {
        var e = Engine(difficulty: .medium, seed: 3)
        let before = e.board
        if let b = e.blocks.first { e.slide(b.id, .up) }
        e.markUndoPoint(before)
        let data = try JSONEncoder().encode(e)
        #expect(try JSONDecoder().decode(Engine.self, from: data) == e)
    }
}

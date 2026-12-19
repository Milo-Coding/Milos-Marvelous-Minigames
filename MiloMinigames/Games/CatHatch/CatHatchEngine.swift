import Foundation

/// Cat Hatch: colored Blocks, each a hatch with room for a number of cats,
/// slide around a grid one cell at a time. A Block that slides onto a Cat of
/// its own color swallows it; a Cat of any other color is in the way, like a
/// Wall. A Block that has taken all the Cats it has room for is gone. Drop
/// every Cat before the timer runs out.
struct CatHatchEngine: Codable, Equatable, Sendable {
    struct Cell: Codable, Hashable, Sendable {
        var row: Int
        var col: Int
        init(_ row: Int, _ col: Int) { self.row = row; self.col = col }
        func moved(_ d: Direction, by n: Int = 1) -> Cell { Cell(row + d.dRow * n, col + d.dCol * n) }
    }

    enum Direction: String, Codable, CaseIterable, Sendable {
        case up, down, left, right
        var dRow: Int { self == .up ? -1 : self == .down ? 1 : 0 }
        var dCol: Int { self == .left ? -1 : self == .right ? 1 : 0 }
    }

    struct Block: Codable, Equatable, Identifiable, Sendable {
        let id: Int
        let color: Int
        /// The cells it covers, relative to (row, col); the smallest row and col are 0.
        let shape: [Cell]
        var row: Int
        var col: Int
        /// How many more Cats it has room for.
        var room: Int

        var cells: [Cell] { shape.map { Cell(row + $0.row, col + $0.col) } }
        var height: Int { (shape.map(\.row).max() ?? 0) + 1 }
        var width: Int { (shape.map(\.col).max() ?? 0) + 1 }
    }

    struct Cat: Codable, Equatable, Identifiable, Sendable {
        let id: Int
        let color: Int
        let cell: Cell
    }

    /// Everything that changes as the player slides: what Undo and Restart bring back.
    struct Board: Codable, Equatable, Sendable {
        var blocks: [Block]
        var cats: [Cat]
    }

    struct Move: Equatable, Sendable {
        let block: Int
        let direction: Direction
    }

    enum SlideResult: Equatable, Sendable {
        case blocked
        /// Moved one cell, swallowing these Cats; `emptied` when that filled the Block and it's gone.
        case moved(dropped: [Int], emptied: Bool)
    }

    struct Config: Equatable, Sendable {
        let size: Int
        let colors: Int
        let blocks: Int
        let walls: Int
        let seconds: Int
        /// The fewest Cats a board may have.
        let minCats: Int
        /// The most Cats one Block takes.
        let maxRoom: Int
        /// Random slides used to plant the Cats.
        let walkSteps: Int

        static func of(_ d: PuzzleDifficulty) -> Config {
            switch d {
            case .easy: Config(size: 6, colors: 3, blocks: 6, walls: 0, seconds: 120, minCats: 9, maxRoom: 2, walkSteps: 40)
            case .medium: Config(size: 7, colors: 4, blocks: 8, walls: 3, seconds: 150, minCats: 13, maxRoom: 3, walkSteps: 70)
            case .hard: Config(size: 8, colors: 5, blocks: 10, walls: 5, seconds: 180, minCats: 18, maxRoom: 3, walkSteps: 110)
            }
        }
    }

    static let colorNames = ["Red", "Blue", "Green", "Yellow", "Purple"]
    /// Undo keeps this many earlier boards.
    static let undoDepth = 200

    let difficulty: PuzzleDifficulty
    let size: Int
    let walls: Set<Cell>
    private(set) var board: Board
    private(set) var timeLeft: Double
    let totalCats: Int
    private(set) var moves = 0
    private let start: Board
    private let startSeconds: Double
    private var history: [Board] = []

    var blocks: [Block] { board.blocks }
    var cats: [Cat] { board.cats }
    var dropped: Int { totalCats - board.cats.count }
    var isWon: Bool { board.cats.isEmpty }
    var isOutOfTime: Bool { !isWon && timeLeft <= 0 }
    var isFinished: Bool { isWon || isOutOfTime }
    var hasStarted: Bool { moves > 0 }
    var canUndo: Bool { !history.isEmpty && !isFinished }

    // MARK: - Setup

    init(difficulty: PuzzleDifficulty, seed: UInt64) {
        let config = Config.of(difficulty)
        var rng = SeededGenerator(seed: seed)
        var dealt: (walls: Set<Cell>, board: Board, solution: [Move])?
        while dealt == nil { dealt = Self.deal(config, rng: &rng) }
        self.init(difficulty: difficulty, size: config.size, walls: dealt!.walls, board: dealt!.board, seconds: Double(config.seconds))
    }

    /// A game on a hand-made board (for tests).
    init(difficulty: PuzzleDifficulty = .easy, size: Int, walls: Set<Cell> = [], board: Board, seconds: Double = 120) {
        self.difficulty = difficulty
        self.size = size
        self.walls = walls
        self.board = board
        start = board
        totalCats = board.cats.count
        timeLeft = seconds
        startSeconds = seconds
    }

    /// Every block shape, in every turn, with its smallest row and col at 0.
    static let shapes: [[Cell]] = {
        let bases: [[Cell]] = [
            [Cell(0, 0), Cell(0, 1)],
            [Cell(0, 0), Cell(0, 1), Cell(0, 2)],
            [Cell(0, 0), Cell(1, 0), Cell(1, 1)],
            [Cell(0, 0), Cell(0, 1), Cell(0, 2), Cell(0, 3)],
            [Cell(0, 0), Cell(1, 0), Cell(2, 0), Cell(2, 1)],
            [Cell(0, 0), Cell(0, 1), Cell(0, 2), Cell(1, 1)],
            [Cell(0, 0), Cell(0, 1), Cell(1, 0), Cell(1, 1)],
        ]
        var all: [[Cell]] = []
        for base in bases {
            var s = base
            for _ in 0..<4 {
                for variant in [s, s.map { Cell($0.row, -$0.col) }] {
                    let n = normalized(variant)
                    if !all.contains(where: { Set($0) == Set(n) }) { all.append(n) }
                }
                s = s.map { Cell($0.col, -$0.row) }
            }
        }
        return all
    }()

    private static func normalized(_ cells: [Cell]) -> [Cell] {
        let r = cells.map(\.row).min()!, c = cells.map(\.col).min()!
        return cells.map { Cell($0.row - r, $0.col - c) }.sorted { ($0.row, $0.col) < ($1.row, $1.col) }
    }

    /// Places Walls and Blocks, then slides the Blocks around at random. A
    /// cell that started empty and was first reached by Block B gets to hold
    /// a Cat of B's color: replaying those slides swallows every Cat before
    /// any other Block could need its cell, so the board can always be solved.
    /// Returns nil when this try came out too thin.
    /// `solution` is the walk's slides, which solve the board when replayed
    /// (skipping slides of Blocks already gone).
    static func deal(_ c: Config, rng: inout SeededGenerator) -> (walls: Set<Cell>, board: Board, solution: [Move])? {
        let all = (0..<c.size).flatMap { r in (0..<c.size).map { Cell(r, $0) } }
        let walls = Set(all.shuffled(using: &rng).prefix(c.walls))
        var taken = walls
        var blocks: [Block] = []
        for i in 0..<c.blocks {
            var placed = false
            for _ in 0..<60 {
                let shape = shapes.randomElement(using: &rng)!
                let h = shape.map(\.row).max()! + 1, w = shape.map(\.col).max()! + 1
                let b = Block(id: i, color: i % c.colors, shape: shape,
                              row: Int.random(in: 0...(c.size - h), using: &rng),
                              col: Int.random(in: 0...(c.size - w), using: &rng), room: 0)
                if b.cells.allSatisfy({ !taken.contains($0) }) {
                    taken.formUnion(b.cells)
                    blocks.append(b)
                    placed = true
                    break
                }
            }
            if !placed { return nil }
        }
        let startBlocks = blocks
        // The walk: slide random Blocks random distances through empty cells.
        // `owner` holds each cell's Block index, -2 for a Wall, -1 when empty.
        let n = c.size
        var owner = [Int](repeating: -1, count: n * n)
        for w in walls { owner[w.row * n + w.col] = -2 }
        for (i, b) in blocks.enumerated() { for cell in b.cells { owner[cell.row * n + cell.col] = i } }
        let startEmpty = owner.map { $0 == -1 }
        var firstReached = [Int](repeating: -1, count: n * n)
        var order: [Cell] = []
        var solution: [Move] = []
        for _ in 0..<c.walkSteps {
            let i = Int.random(in: 0..<blocks.count, using: &rng)
            let d = Direction.allCases.randomElement(using: &rng)!
            let distance = Int.random(in: 1...n, using: &rng)
            for _ in 0..<distance {
                let next = blocks[i].cells.map { $0.moved(d) }
                guard next.allSatisfy({ $0.row >= 0 && $0.row < n && $0.col >= 0 && $0.col < n && (owner[$0.row * n + $0.col] == -1 || owner[$0.row * n + $0.col] == i) }) else { break }
                for cell in blocks[i].cells { owner[cell.row * n + cell.col] = -1 }
                for cell in next { owner[cell.row * n + cell.col] = i }
                blocks[i].row += d.dRow
                blocks[i].col += d.dCol
                solution.append(Move(block: i, direction: d))
                for cell in next where startEmpty[cell.row * n + cell.col] && firstReached[cell.row * n + cell.col] == -1 {
                    firstReached[cell.row * n + cell.col] = i
                    order.append(cell)
                }
            }
        }
        // Plant Cats: 1...maxRoom per Block, picked from the cells it reached first.
        var cats: [Cat] = []
        var room = [Int](repeating: 0, count: blocks.count)
        for i in blocks.indices {
            let reached = order.filter { firstReached[$0.row * n + $0.col] == i }
            guard !reached.isEmpty else { return nil }
            let k = Int.random(in: 1...min(c.maxRoom, reached.count), using: &rng)
            for cell in reached.shuffled(using: &rng).prefix(k) {
                cats.append(Cat(id: cats.count, color: startBlocks[i].color, cell: cell))
            }
            room[i] = k
        }
        guard cats.count >= c.minCats else { return nil }
        var finalBlocks = startBlocks
        for i in finalBlocks.indices { finalBlocks[i].room = room[i] }
        cats.shuffle(using: &rng)
        cats = cats.enumerated().map { Cat(id: $0.offset, color: $0.element.color, cell: $0.element.cell) }
        return (walls, Board(blocks: finalBlocks, cats: cats), solution)
    }

    // MARK: - Play

    func block(_ id: Int) -> Block? { board.blocks.first { $0.id == id } }

    /// Whether Block `id` can slide one cell in direction `d`.
    func canSlide(_ id: Int, _ d: Direction) -> Bool { swallowed(by: id, sliding: d) != nil }

    /// The Cats Block `id` would swallow sliding one cell `d`, or nil if it can't.
    private func swallowed(by id: Int, sliding d: Direction) -> [Cat]? {
        guard !isFinished, let b = block(id) else { return nil }
        let others = Set(board.blocks.filter { $0.id != id }.flatMap(\.cells))
        var taken: [Cat] = []
        for cell in b.cells.map({ $0.moved(d) }) {
            guard cell.row >= 0, cell.row < size, cell.col >= 0, cell.col < size,
                  !walls.contains(cell), !others.contains(cell) else { return nil }
            if let cat = board.cats.first(where: { $0.cell == cell }) {
                guard cat.color == b.color else { return nil }
                taken.append(cat)
            }
        }
        return taken.count <= b.room ? taken : nil
    }

    /// Slides Block `id` one cell. Call `markUndoPoint` before the first
    /// slide of a drag so the whole drag undoes at once.
    @discardableResult
    mutating func slide(_ id: Int, _ d: Direction) -> SlideResult {
        guard let taken = swallowed(by: id, sliding: d), let i = board.blocks.firstIndex(where: { $0.id == id }) else { return .blocked }
        board.blocks[i].row += d.dRow
        board.blocks[i].col += d.dCol
        board.blocks[i].room -= taken.count
        let ids = Set(taken.map(\.id))
        board.cats.removeAll { ids.contains($0.id) }
        moves += 1
        let emptied = !taken.isEmpty && board.blocks[i].room == 0
        if emptied { board.blocks.remove(at: i) }
        return .moved(dropped: taken.map(\.id), emptied: emptied)
    }

    /// Remembers `before` (the board as a drag began) for Undo, if the board has moved on since.
    mutating func markUndoPoint(_ before: Board) {
        guard before != board else { return }
        history.append(before)
        if history.count > Self.undoDepth { history.removeFirst() }
    }

    mutating func undo() {
        guard canUndo, let last = history.popLast() else { return }
        board = last
    }

    /// The same board again, with the full time.
    mutating func restart() {
        board = start
        history = []
        timeLeft = startSeconds
        moves = 0
    }

    mutating func tick(_ seconds: Double) {
        guard !isFinished else { return }
        timeLeft = max(0, timeLeft - seconds)
    }
}

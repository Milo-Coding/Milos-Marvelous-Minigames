import Foundation

/// Cat Hatch: colored Blocks, each a hatch with room for a number of cats,
/// slide around a grid one cell at a time. A Block that slides onto a Cat of
/// its own color swallows it; a Cat of any other color is in the way, like a
/// Wall. A Block that has taken all the Cats it has room for is gone. Drop
/// every Cat, in as few moves as possible.
struct CatHatchEngine: LevelEngine, Equatable {
    static let canLose = false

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
        /// The fewest Cats a board may have.
        let minCats: Int
        /// The most Cats one Block takes.
        let maxRoom: Int
        /// Random slides used to plant the Cats.
        let walkSteps: Int
        /// How many Blocks should start shut in, so others must be moved out of the way.
        let stuck: Int

        static func of(level: Int) -> Config {
            let blocks = LevelCurve.ramp(level, from: 3, to: 8)
            return Config(size: LevelCurve.ramp(level, from: 6, to: 10), colors: min(6, blocks), blocks: blocks,
                          walls: LevelCurve.ramp(level, from: 2, to: 13),
                          minCats: LevelCurve.ramp(level, from: 6, to: 24), maxRoom: LevelCurve.ramp(level, from: 3, to: 6),
                          walkSteps: LevelCurve.ramp(level, from: 300, to: 2000),
                          // A Challenge shuts in two more.
                          stuck: min(blocks - 1, LevelCurve.ramp(level, from: 0, to: 3) + (LevelCurve.isChallenge(level) ? 2 : 0)))
        }
    }

    static let colorNames = ["Red", "Blue", "Green", "Yellow", "Purple", "Teal"]
    /// Undo keeps this many earlier boards.
    static let undoDepth = 200

    let level: Int
    let size: Int
    let walls: Set<Cell>
    private(set) var board: Board
    let totalCats: Int
    /// How often a Block was moved. Dragging the same Block again straight
    /// away is still the same move. Undone moves count.
    private(set) var moves = 0
    private var lastMoved: Int?
    /// A good number of moves, which the Stars are measured against.
    let par: Int
    private let start: Board
    private var history: [Board] = []

    var blocks: [Block] { board.blocks }
    var cats: [Cat] { board.cats }
    var dropped: Int { totalCats - board.cats.count }
    var isWon: Bool { board.cats.isEmpty }
    var isLost: Bool { false }
    /// The most moves that still earn 3 and 2 Stars.
    var starLimits: (three: Int, two: Int) { (par + 1 + par / 5, par * 2) }
    /// What finishing with this many moves would earn.
    var stars: Int { moves <= starLimits.three ? 3 : moves <= starLimits.two ? 2 : 1 }
    var hasStarted: Bool { moves > 0 }
    var canUndo: Bool { !history.isEmpty && !isFinished }

    // MARK: - Setup

    init(level: Int) {
        let config = Config.of(level: level)
        var rng = SeededGenerator(seed: LevelCurve.seed(level, gameID: "catHatch"))
        // Shut-in Blocks are rare, so after enough tries the best deal will do.
        var best: (game: CatHatchEngine, stuck: Int)?
        var tries = 0
        while best == nil || (best!.stuck < config.stuck && tries < 500) {
            tries += 1
            guard let dealt = Self.deal(config, stuck: best.map { $0.stuck + 1 } ?? 0, rng: &rng),
                  let par = Self.fewestMoves(size: config.size, walls: dealt.walls, board: dealt.board) else { continue }
            best = (CatHatchEngine(level: level, size: config.size, walls: dealt.walls, board: dealt.board, par: par),
                    Self.stuckBlocks(size: config.size, walls: dealt.walls, board: dealt.board))
        }
        self = best!.game
    }

    /// A game on a hand-made board (for tests).
    init(level: Int = 1, size: Int, walls: Set<Cell> = [], board: Board, par: Int = 1) {
        self.level = level
        self.size = size
        self.walls = walls
        self.board = board
        self.par = par
        start = board
        totalCats = board.cats.count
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
    /// Returns nil when this try came out too thin or too easy.
    /// `solution` is the walk's slides, which solve the board when replayed
    /// (skipping slides of Blocks already gone).
    static func deal(_ c: Config, stuck: Int? = nil, rng: inout SeededGenerator) -> (walls: Set<Cell>, board: Board, solution: [Move])? {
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
        var claimed = [Int](repeating: 0, count: blocks.count)
        var solution: [Move] = []
        for _ in 0..<c.walkSteps {
            // Of two Blocks, move the one that has reached fewer cells, so
            // every color gets room for its Cats.
            let one = Int.random(in: 0..<blocks.count, using: &rng), other = Int.random(in: 0..<blocks.count, using: &rng)
            let i = claimed[other] < claimed[one] ? other : one
            let d = Direction.allCases.randomElement(using: &rng)!
            let distance = Int.random(in: 1...n, using: &rng)
            for _ in 0..<distance {
                let shape = blocks[i].shape, row = blocks[i].row, col = blocks[i].col
                let open = shape.allSatisfy {
                    let r = row + d.dRow + $0.row, c = col + d.dCol + $0.col
                    guard r >= 0, r < n, c >= 0, c < n else { return false }
                    return owner[r * n + c] == -1 || owner[r * n + c] == i
                }
                guard open else { break }
                for s in shape { owner[(row + s.row) * n + col + s.col] = -1 }
                for s in shape { owner[(row + d.dRow + s.row) * n + col + d.dCol + s.col] = i }
                blocks[i].row += d.dRow
                blocks[i].col += d.dCol
                solution.append(Move(block: i, direction: d))
                for cell in blocks[i].cells where startEmpty[cell.row * n + cell.col] && firstReached[cell.row * n + cell.col] == -1 {
                    firstReached[cell.row * n + cell.col] = i
                    claimed[i] += 1
                    order.append(cell)
                }
            }
        }
        // Plant Cats, never beside a Block of their color, and further off
        // where there's room.
        var picks: [[Cell]] = []
        for i in blocks.indices {
            let sameColor = startBlocks.filter { $0.color == startBlocks[i].color }.flatMap(\.cells)
            let reached = order.filter { firstReached[$0.row * n + $0.col] == i }.shuffled(using: &rng).map { cell in
                (cell: cell, steps: sameColor.map { abs($0.row - cell.row) + abs($0.col - cell.col) }.min()!)
            }
            let spots = reached.filter { $0.steps >= 3 } + reached.filter { $0.steps == 2 }
            guard !spots.isEmpty else { return nil }
            picks.append(spots.prefix(c.maxRoom).map(\.cell))
        }
        var total = picks.reduce(0) { $0 + $1.count }
        guard total >= c.minCats else { return nil }
        let target = c.minCats + Int.random(in: 0...2, using: &rng)
        while total > target {
            let i = picks.indices.filter { picks[$0].count > 1 }.randomElement(using: &rng)!
            picks[i].removeLast()
            total -= 1
        }
        var cats: [Cat] = []
        var finalBlocks = startBlocks
        for (i, pick) in picks.enumerated() {
            for cell in pick { cats.append(Cat(id: cats.count, color: startBlocks[i].color, cell: cell)) }
            finalBlocks[i].room = pick.count
        }
        guard stuckBlocks(size: n, walls: walls, board: Board(blocks: finalBlocks, cats: cats)) >= stuck ?? c.stuck else { return nil }
        cats.shuffle(using: &rng)
        cats = cats.enumerated().map { Cat(id: $0.offset, color: $0.element.color, cell: $0.element.cell) }
        return (walls, Board(blocks: finalBlocks, cats: cats), solution)
    }

    /// How many Blocks stay shut in until some Block is moved out of the way
    /// (dragged without dropping a Cat). It plays generously: a Block that can
    /// reach any Cat of its color vanishes, along with that color's Cats.
    /// Blocks still stuck after that are stuck in real play too, until one of
    /// them is moved aside. So the count may be too low, never too high.
    static func stuckBlocks(size n: Int, walls: Set<Cell>, board: Board) -> Int {
        var stuck = board.blocks
        var gone: Set<Int> = []
        var freed = true
        while freed, !stuck.isEmpty {
            freed = false
            for b in stuck where canReachACat(b, size: n, walls: walls, cats: board.cats, blocks: stuck, gone: gone) {
                stuck.removeAll { $0.id == b.id }
                gone.insert(b.color)
                freed = true
            }
        }
        return stuck.count
    }

    private static func canReachACat(_ b: Block, size n: Int, walls: Set<Cell>, cats: [Cat], blocks: [Block], gone: Set<Int>) -> Bool {
        var shut = [Bool](repeating: false, count: n * n)
        var goal = shut, seen = shut
        for w in walls { shut[w.row * n + w.col] = true }
        for o in blocks where o.id != b.id { for cell in o.cells { shut[cell.row * n + cell.col] = true } }
        for cat in cats {
            if cat.color == b.color { goal[cat.cell.row * n + cat.cell.col] = true }
            else if !gone.contains(cat.color) { shut[cat.cell.row * n + cat.cell.col] = true }
        }
        var queue = [Cell(b.row, b.col)]
        seen[b.row * n + b.col] = true
        while let at = queue.popLast() {
            for d in Direction.allCases {
                let to = at.moved(d)
                guard to.row >= 0, to.col >= 0, to.row < n, to.col < n, !seen[to.row * n + to.col],
                      b.shape.allSatisfy({ to.row + $0.row < n && to.col + $0.col < n && !shut[(to.row + $0.row) * n + to.col + $0.col] })
                else { continue }
                if b.shape.contains(where: { goal[(to.row + $0.row) * n + to.col + $0.col] }) { return true }
                seen[to.row * n + to.col] = true
                queue.append(to)
            }
        }
        return false
    }

    /// About the fewest moves that drop every Cat, or nil if it would take more
    /// than `limit`. One move drags a Block anywhere it can reach, taking the
    /// Cats it meets. A Block that can fill up always does, as that only
    /// clears the way. When none can, every place any Block could be left is
    /// tried, and the few boards that open up the most are followed.
    static func fewestMoves(size n: Int, walls: Set<Cell>, board: Board, limit: Int = 30, width: Int = 12) -> Int? {
        struct Node { var board: Board; var moves: Int; var open: Int }
        /// Fills every Block that can be filled; returns how far the rest can go.
        func settle(_ node: inout Node) -> [(block: Int, cells: [Cell], cats: Set<Int>)] {
            while true {
                var reaches: [(block: Int, cells: [Cell], cats: Set<Int>)] = []
                var filled = false
                for b in node.board.blocks {
                    let r = reach(b, size: n, walls: walls, board: node.board)
                    if r.cats.count >= b.room {
                        let taken = Set(r.cats.prefix(b.room))
                        node.board.cats.removeAll { taken.contains($0.id) }
                        node.board.blocks.removeAll { $0.id == b.id }
                        node.moves += 1
                        filled = true
                        break
                    }
                    reaches.append((b.id, r.cells, Set(r.cats)))
                }
                if !filled {
                    node.open = reaches.reduce(0) { $0 + $1.cells.count + $1.cats.count * 8 }
                    return reaches
                }
            }
        }
        var first = Node(board: board, moves: 0, open: 0)
        var beam = [(first, settle(&first))]
        beam[0].0 = first
        var seen: Set<[Int]> = []
        var best: Int?
        while !beam.isEmpty {
            var next: [(Node, [(block: Int, cells: [Cell], cats: Set<Int>)])] = []
            for (node, reaches) in beam {
                if node.board.cats.isEmpty { best = min(best ?? .max, node.moves); continue }
                guard node.moves < min(limit, best ?? .max) else { continue }
                for r in reaches {
                    let i = node.board.blocks.firstIndex { $0.id == r.block }!
                    // The spots furthest from here open the most; a few are enough.
                    let home = node.board.blocks[i]
                    let spots = r.cells.sorted {
                        let a = abs($0.row - home.row) + abs($0.col - home.col), b = abs($1.row - home.row) + abs($1.col - home.col)
                        return (b, $0.row, $0.col) < (a, $1.row, $1.col)
                    }
                    for spot in spots.prefix(12) {
                        var to = node
                        to.board.blocks[i].row = spot.row
                        to.board.blocks[i].col = spot.col
                        to.board.cats.removeAll { r.cats.contains($0.id) }
                        to.board.blocks[i].room -= r.cats.count
                        to.moves += 1
                        let key = to.board.blocks.flatMap { [$0.id, $0.row, $0.col] } + [-1, to.board.cats.count]
                        guard seen.insert(key).inserted else { continue }
                        let after = settle(&to)
                        next.append((to, after))
                    }
                }
            }
            // Fewest Cats left first, then the most room to move.
            beam = next.enumerated().sorted {
                let a = $0.element.0, b = $1.element.0
                return (a.board.blocks.count, a.moves, -a.open, $0.offset) < (b.board.blocks.count, b.moves, -b.open, $1.offset)
            }.prefix(width).map(\.element)
        }
        return best
    }

    /// Everywhere a Block can slide to, and the Cats it would take on the way.
    private static func reach(_ b: Block, size n: Int, walls: Set<Cell>, board: Board) -> (cells: [Cell], cats: [Int]) {
        var shut = [Bool](repeating: false, count: n * n), seen = shut
        var catAt = [Int](repeating: -1, count: n * n)
        for w in walls { shut[w.row * n + w.col] = true }
        for o in board.blocks where o.id != b.id { for cell in o.cells { shut[cell.row * n + cell.col] = true } }
        for cat in board.cats {
            if cat.color == b.color { catAt[cat.cell.row * n + cat.cell.col] = cat.id } else { shut[cat.cell.row * n + cat.cell.col] = true }
        }
        var queue = [Cell(b.row, b.col)], cells = queue, cats: [Int] = []
        seen[b.row * n + b.col] = true
        while let at = queue.popLast() {
            for d in Direction.allCases {
                let to = at.moved(d)
                guard to.row >= 0, to.col >= 0, to.row + b.height <= n, to.col + b.width <= n, !seen[to.row * n + to.col],
                      b.shape.allSatisfy({ !shut[(to.row + $0.row) * n + to.col + $0.col] }) else { continue }
                seen[to.row * n + to.col] = true
                for c in b.shape {
                    let k = (to.row + c.row) * n + to.col + c.col
                    if catAt[k] >= 0 { cats.append(catAt[k]); catAt[k] = -1 }
                }
                queue.append(to)
                cells.append(to)
            }
        }
        return (cells, cats)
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
        if lastMoved != id { moves += 1 }
        lastMoved = id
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
        lastMoved = nil
    }

    /// The board as it was dealt.
    func restarted() -> Self { CatHatchEngine(level: level, size: size, walls: walls, board: start, par: par) }
}

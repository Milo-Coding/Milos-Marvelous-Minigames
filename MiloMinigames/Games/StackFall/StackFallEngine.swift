import Foundation

/// Stack Fall: four-block pieces fall into a 10×20 Well. Move and turn them
/// as they fall; a full row clears. Pieces come from a shuffled Bag of all
/// seven, one may be kept in Hold, and the game ends when a new piece has no
/// room to appear.
struct StackFallEngine: Codable, Equatable, Sendable {
    static let columns = 10
    static let rows = 20
    /// Seconds a landed piece waits before it locks.
    static let lockDelay = 0.5
    /// How many moves or turns may restart the lock wait for one piece.
    static let maxLockResets = 15
    static let previewCount = 3

    struct Cell: Codable, Hashable, Sendable {
        var row: Int
        var col: Int
    }

    enum Kind: Int, Codable, CaseIterable, Sendable {
        case i, o, t, s, z, j, l

        /// The square the piece turns inside.
        var box: Int {
            switch self {
            case .i: 4
            case .o: 2
            default: 3
            }
        }

        /// Cells in the box before any turn; row 0 is the top.
        var spawnCells: [Cell] {
            let pairs: [(Int, Int)] = switch self {
            case .i: [(1, 0), (1, 1), (1, 2), (1, 3)]
            case .o: [(0, 0), (0, 1), (1, 0), (1, 1)]
            case .t: [(0, 1), (1, 0), (1, 1), (1, 2)]
            case .s: [(0, 1), (0, 2), (1, 0), (1, 1)]
            case .z: [(0, 0), (0, 1), (1, 1), (1, 2)]
            case .j: [(0, 0), (1, 0), (1, 1), (1, 2)]
            case .l: [(0, 2), (1, 0), (1, 1), (1, 2)]
            }
            return pairs.map { Cell(row: $0.0, col: $0.1) }
        }

        /// Cells in the box after `rotation` quarter turns clockwise.
        func cells(rotation: Int) -> [Cell] {
            var cells = spawnCells
            for _ in 0..<(rotation % 4) {
                cells = cells.map { Cell(row: $0.col, col: box - 1 - $0.row) }
            }
            return cells
        }
    }

    /// The falling piece: its kind, turn, and the box's top-left in the Well.
    struct Piece: Codable, Equatable, Sendable {
        var kind: Kind
        var rotation = 0
        var row: Int
        var col: Int

        var cells: [Cell] {
            kind.cells(rotation: rotation).map { Cell(row: row + $0.row, col: col + $0.col) }
        }

        static func spawn(_ kind: Kind) -> Piece {
            switch kind {
            case .i: Piece(kind: kind, row: -1, col: 3)
            case .o: Piece(kind: kind, row: 0, col: 4)
            default: Piece(kind: kind, row: 0, col: 3)
            }
        }
    }

    /// Shifts (columns right, rows down) tried in order when a clockwise turn
    /// from each rotation is blocked, so pieces can turn against walls and
    /// other blocks.
    static func kicks(_ kind: Kind, from rotation: Int) -> [(Int, Int)] {
        // Written y-up as (x, y) and flipped to rows below.
        let up: [[(Int, Int)]] = kind == .i ? [
            [(0, 0), (-2, 0), (1, 0), (-2, -1), (1, 2)],
            [(0, 0), (-1, 0), (2, 0), (-1, 2), (2, -1)],
            [(0, 0), (2, 0), (-1, 0), (2, 1), (-1, -2)],
            [(0, 0), (1, 0), (-2, 0), (1, -2), (-2, 1)],
        ] : [
            [(0, 0), (-1, 0), (-1, 1), (0, -2), (-1, -2)],
            [(0, 0), (1, 0), (1, -1), (0, 2), (1, 2)],
            [(0, 0), (1, 0), (1, 1), (0, -2), (1, -2)],
            [(0, 0), (-1, 0), (-1, -1), (0, 2), (-1, 2)],
        ]
        return up[rotation % 4].map { ($0.0, -$0.1) }
    }

    /// What locking a piece cleared.
    struct Clear: Equatable, Sendable {
        /// Rows that cleared, numbered as they were before clearing.
        let rows: [Int]
        let points: Int
    }

    let difficulty: PuzzleDifficulty
    let startLevel: Int
    /// Each cell's piece kind, or nil when empty; row 0 is the top.
    private(set) var grid: [[Kind?]]
    private(set) var active: Piece
    private(set) var hold: Kind?
    /// Hold can be used once per piece.
    private(set) var canHold = true
    /// Upcoming pieces, the next first; always at least a Bag's worth.
    private(set) var queue: [Kind] = []
    private(set) var score = 0
    private(set) var lines = 0
    /// Pieces locked so far.
    private(set) var locked = 0
    private(set) var isOver = false
    private var rng: SeededGenerator
    private var fallTimer = 0.0
    private var lockTimer = 0.0
    private var lockResets = 0
    /// The lowest row the piece has reached; going lower gives fresh resets.
    private var lowestRow: Int

    static func startLevel(_ d: PuzzleDifficulty) -> Int {
        switch d {
        case .easy: 1
        case .medium: 5
        case .hard: 10
        }
    }

    // MARK: - Setup

    init(difficulty: PuzzleDifficulty, seed: UInt64) {
        self.difficulty = difficulty
        startLevel = Self.startLevel(difficulty)
        rng = SeededGenerator(seed: seed)
        grid = Self.emptyGrid
        active = .spawn(.i)
        lowestRow = active.row
        refillQueue()
        spawn(takeNext())
    }

    /// A game on a hand-made Well (rows of "X" and ".", bottom-aligned) with
    /// the given pieces coming next (for tests).
    init(well rows: [String], next: [Kind], difficulty: PuzzleDifficulty = .easy, seed: UInt64 = 1) {
        self.difficulty = difficulty
        startLevel = Self.startLevel(difficulty)
        rng = SeededGenerator(seed: seed)
        var g = Self.emptyGrid
        for (i, line) in rows.reversed().enumerated() {
            for (c, ch) in line.enumerated() where ch == "X" { g[Self.rows - 1 - i][c] = .o }
        }
        grid = g
        active = .spawn(next[0])
        lowestRow = active.row
        queue = Array(next.dropFirst())
        refillQueue()
        spawn(next[0])
    }

    static var emptyGrid: [[Kind?]] {
        Array(repeating: Array(repeating: nil, count: columns), count: rows)
    }

    private mutating func refillQueue() {
        while queue.count < Kind.allCases.count + Self.previewCount {
            queue += Kind.allCases.shuffled(using: &rng)
        }
    }

    private mutating func takeNext() -> Kind {
        let k = queue.removeFirst()
        refillQueue()
        return k
    }

    private mutating func spawn(_ kind: Kind) {
        active = .spawn(kind)
        fallTimer = 0
        lockTimer = 0
        lockResets = 0
        lowestRow = active.row
        if !fits(active) { isOver = true }
    }

    // MARK: - State

    var isFinished: Bool { isOver }
    var hasStarted: Bool { locked > 0 || score > 0 }
    var level: Int { startLevel + lines / 10 }
    var next: [Kind] { Array(queue.prefix(Self.previewCount)) }

    /// Seconds per row of falling: 1 at level 1, shrinking to 0.05 by level 15.
    static func fallInterval(level: Int) -> Double {
        max(0.05, pow(0.05, Double(level - 1) / 14))
    }

    func fits(_ p: Piece) -> Bool {
        p.cells.allSatisfy { c in
            c.col >= 0 && c.col < Self.columns && c.row < Self.rows && (c.row < 0 || grid[c.row][c.col] == nil)
        }
    }

    private func moved(_ p: Piece, rows: Int = 0, cols: Int = 0) -> Piece {
        var q = p
        q.row += rows
        q.col += cols
        return q
    }

    var isGrounded: Bool { !fits(moved(active, rows: 1)) }

    /// Where the falling piece would land.
    var ghost: Piece {
        var p = active
        while fits(moved(p, rows: 1)) { p.row += 1 }
        return p
    }

    // MARK: - Moves

    @discardableResult
    mutating func move(by cols: Int) -> Bool {
        guard !isOver else { return false }
        let p = moved(active, cols: cols)
        guard fits(p) else { return false }
        active = p
        shifted()
        return true
    }

    /// A quarter turn clockwise, shifting the piece if the turn is blocked.
    @discardableResult
    mutating func rotate() -> Bool {
        guard !isOver, active.kind != .o else { return false }
        for (dc, dr) in Self.kicks(active.kind, from: active.rotation) {
            var p = moved(active, rows: dr, cols: dc)
            p.rotation = (active.rotation + 1) % 4
            if fits(p) {
                active = p
                shifted()
                return true
            }
        }
        return false
    }

    /// A move or turn while landed restarts the lock wait, a limited number of times.
    private mutating func shifted() {
        if active.row > lowestRow {
            lowestRow = active.row
            lockResets = 0
        }
        if lockResets < Self.maxLockResets {
            if lockTimer > 0 { lockResets += 1 }
            lockTimer = 0
        }
    }

    /// One row down, for a point.
    @discardableResult
    mutating func softDrop() -> Bool {
        guard !isOver, !isGrounded else { return false }
        active.row += 1
        score += 1
        fallTimer = 0
        shifted()
        return true
    }

    /// Straight to the bottom for 2 points a row, locking at once.
    @discardableResult
    mutating func hardDrop() -> Clear? {
        guard !isOver else { return nil }
        let landed = ghost
        score += 2 * (landed.row - active.row)
        active = landed
        return lock()
    }

    /// Swaps the falling piece with Hold (or the next piece when Hold is empty).
    @discardableResult
    mutating func holdPiece() -> Bool {
        guard !isOver, canHold else { return false }
        let current = active.kind
        let incoming = hold ?? takeNext()
        hold = current
        spawn(incoming)
        canHold = false
        return true
    }

    /// Lets `seconds` pass: the piece falls, and a landed piece locks once its
    /// wait runs out. Returns what that lock cleared, if anything locked.
    @discardableResult
    mutating func tick(_ seconds: Double) -> Clear? {
        guard !isOver else { return nil }
        if isGrounded {
            fallTimer = 0
            lockTimer += seconds
            return lockTimer >= Self.lockDelay ? lock() : nil
        }
        fallTimer += seconds
        let interval = Self.fallInterval(level: level)
        while fallTimer >= interval, !isGrounded {
            fallTimer -= interval
            active.row += 1
            if active.row > lowestRow {
                lowestRow = active.row
                lockResets = 0
            }
        }
        if isGrounded { fallTimer = 0 }
        return nil
    }

    /// Fixes the piece in the Well, clears full rows and brings the next piece.
    /// Returns nil only when the game is over.
    @discardableResult
    private mutating func lock() -> Clear? {
        let cells = active.cells
        for c in cells where c.row >= 0 { grid[c.row][c.col] = active.kind }
        locked += 1
        canHold = true
        if cells.contains(where: { $0.row < 0 }) {
            isOver = true
            return nil
        }
        let full = (0..<Self.rows).filter { r in grid[r].allSatisfy { $0 != nil } }
        let points = [0, 100, 300, 500, 800][full.count] * level
        if !full.isEmpty {
            grid = Array(repeating: Array(repeating: nil, count: Self.columns), count: full.count)
                + grid.enumerated().filter { !full.contains($0.offset) }.map(\.element)
            lines += full.count
            score += points
        }
        spawn(takeNext())
        return Clear(rows: full, points: points)
    }
}

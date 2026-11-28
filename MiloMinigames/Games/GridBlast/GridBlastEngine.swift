import Foundation

/// Grid Blast: drag the 3 pieces in the Tray onto an 8×8 grid. A full row or
/// column clears. Once all 3 are placed a new Tray is dealt; the game ends
/// when nothing left in the Tray fits. Pieces never rotate.
struct GridBlastEngine: Codable, Equatable, Sendable {
    static let size = 8
    static let traySize = 3

    struct Cell: Codable, Hashable, Sendable {
        var row: Int
        var col: Int
    }

    /// A piece: its cells measured from its top-left corner, and its color.
    struct Piece: Codable, Hashable, Sendable {
        let cells: [Cell]
        let color: Int
        var width: Int { (cells.map(\.col).max() ?? 0) + 1 }
        var height: Int { (cells.map(\.row).max() ?? 0) + 1 }

        /// Builds a piece from rows of "X" (filled) and "." (empty).
        init(_ rows: [String], color: Int) {
            var cells: [Cell] = []
            for (r, line) in rows.enumerated() {
                for (c, ch) in line.enumerated() where ch == "X" { cells.append(Cell(row: r, col: c)) }
            }
            self.init(cells: cells, color: color)
        }

        init(cells: [Cell], color: Int) {
            let minR = cells.map(\.row).min() ?? 0, minC = cells.map(\.col).min() ?? 0
            self.cells = cells.map { Cell(row: $0.row - minR, col: $0.col - minC) }
                .sorted { ($0.row, $0.col) < ($1.row, $1.col) }
            self.color = color
        }

        /// A quarter turn clockwise.
        var turned: Piece {
            Piece(cells: cells.map { Cell(row: $0.col, col: height - 1 - $0.row) }, color: color)
        }
    }

    /// A kind of piece and every distinct turn of it.
    struct Family: Sendable {
        let name: String
        let turns: [Piece]
        var cellCount: Int { turns[0].cells.count }

        init(_ name: String, _ rows: [String], color: Int, turns: Bool = true) {
            self.name = name
            var all = [Piece(rows, color: color)]
            if turns {
                for _ in 0..<3 {
                    let next = all.last!.turned
                    if !all.contains(next) { all.append(next) }
                }
            }
            self.turns = all
        }
    }

    static let families: [Family] = [
        Family("dot", ["X"], color: 0),
        Family("line2", ["XX"], color: 1),
        Family("line3", ["XXX"], color: 2),
        Family("line4", ["XXXX"], color: 3),
        Family("line5", ["XXXXX"], color: 4),
        Family("square2", ["XX", "XX"], color: 5, turns: false),
        Family("square3", ["XXX", "XXX", "XXX"], color: 6, turns: false),
        Family("smallL", ["X.", "XX"], color: 7),
        Family("L", ["X.", "X.", "XX"], color: 8),
        Family("J", [".X", ".X", "XX"], color: 9),
        Family("bigL", ["X..", "X..", "XXX"], color: 10),
        Family("T", ["XXX", ".X."], color: 11),
        Family("S", [".XX", "XX."], color: 1),
        Family("Z", ["XX.", ".XX"], color: 3),
    ]

    /// How often each family is dealt, by difficulty: Easy leans small,
    /// Hard leans on 3×3 squares, 1×5 lines and big Ls.
    static func weight(_ f: Family, _ d: PuzzleDifficulty) -> Double {
        switch d {
        case .easy:
            switch f.name {
            case "line5", "square3", "bigL": 0.3
            case "S", "Z": 0.5
            default: f.cellCount <= 3 ? 3 : 1.2
            }
        case .medium: f.cellCount == 1 ? 0.6 : 1
        case .hard:
            switch f.name {
            case "line5", "square3", "bigL": 2.2
            default: f.cellCount <= 2 ? 0.5 : 1
            }
        }
    }

    enum PlaceError: Error, Equatable { case noPiece, doesNotFit }

    /// What one placement did.
    struct Placement: Equatable, Sendable {
        var rows: [Int] = []
        var cols: [Int] = []
        /// The cells that cleared, with their colors (for the burst).
        var cleared: [Cell: Int] = [:]
        var points = 0
        var lines: Int { rows.count + cols.count }
    }

    let difficulty: PuzzleDifficulty
    /// Each cell's color, or nil when empty; row 0 is the top.
    private(set) var grid: [[Int?]]
    /// The pieces waiting to be placed; nil once placed.
    private(set) var tray: [Piece?]
    private(set) var score = 0
    /// Placements in a row that cleared something.
    private(set) var streak = 0
    private(set) var placements = 0
    private(set) var linesCleared = 0
    private var rng: SeededGenerator

    // MARK: - Setup

    init(difficulty: PuzzleDifficulty, seed: UInt64) {
        self.difficulty = difficulty
        rng = SeededGenerator(seed: seed)
        grid = Self.emptyGrid
        tray = []
        dealTray()
    }

    /// A game on a hand-made grid and Tray (for tests). Rows of "X" and ".".
    init(grid rows: [String], tray: [Piece?], difficulty: PuzzleDifficulty = .medium, seed: UInt64 = 1) {
        self.difficulty = difficulty
        rng = SeededGenerator(seed: seed)
        grid = (0..<Self.size).map { r in
            let line = r < rows.count ? Array(rows[r]) : []
            return (0..<Self.size).map { c in c < line.count && line[c] == "X" ? 0 : nil }
        }
        self.tray = tray
    }

    static var emptyGrid: [[Int?]] {
        Array(repeating: Array(repeating: nil, count: size), count: size)
    }

    private mutating func randomPiece() -> Piece {
        let fams = Self.families
        let weights = fams.map { Self.weight($0, difficulty) }
        var pick = Double.random(in: 0..<weights.reduce(0, +), using: &rng)
        var family = fams[0]
        for (f, w) in zip(fams, weights) {
            if pick < w { family = f; break }
            pick -= w
        }
        return family.turns[Int.random(in: 0..<family.turns.count, using: &rng)]
    }

    /// Deals 3 new pieces. On Easy at least one of them always fits.
    private mutating func dealTray() {
        for _ in 0..<50 {
            tray = (0..<Self.traySize).map { _ in randomPiece() }
            if difficulty != .easy || hasMove { return }
        }
        tray[0] = Self.families[0].turns[0]
    }

    // MARK: - State

    var isOver: Bool { !hasMove }
    var isFinished: Bool { isOver }
    var hasStarted: Bool { placements > 0 }
    var hasMove: Bool { tray.contains { $0.map(fitsAnywhere) ?? false } }
    /// The Streak multiplier the next clear would earn.
    var nextMultiplier: Int { streak + 1 }

    func isFilled(_ c: Cell) -> Bool { grid[c.row][c.col] != nil }

    func fits(_ piece: Piece, at origin: Cell) -> Bool {
        piece.cells.allSatisfy { p in
            let r = origin.row + p.row, c = origin.col + p.col
            return r >= 0 && r < Self.size && c >= 0 && c < Self.size && grid[r][c] == nil
        }
    }

    func fitsAnywhere(_ piece: Piece) -> Bool {
        for r in 0...(Self.size - piece.height) {
            for c in 0...(Self.size - piece.width) where fits(piece, at: Cell(row: r, col: c)) {
                return true
            }
        }
        return false
    }

    /// The rows and columns that would clear if `piece` went at `origin`.
    func wouldClear(_ piece: Piece, at origin: Cell) -> (rows: [Int], cols: [Int]) {
        guard fits(piece, at: origin) else { return ([], []) }
        var filled = grid.map { $0.map { $0 != nil } }
        for p in piece.cells { filled[origin.row + p.row][origin.col + p.col] = true }
        let rows = (0..<Self.size).filter { r in filled[r].allSatisfy { $0 } }
        let cols = (0..<Self.size).filter { c in filled.allSatisfy { $0[c] } }
        return (rows, cols)
    }

    // MARK: - Play

    /// Puts Tray piece `index` with its top-left cell at `origin`.
    @discardableResult
    mutating func place(_ index: Int, at origin: Cell) throws -> Placement {
        guard tray.indices.contains(index), let piece = tray[index] else { throw PlaceError.noPiece }
        guard fits(piece, at: origin) else { throw PlaceError.doesNotFit }
        let (rows, cols) = wouldClear(piece, at: origin)
        for p in piece.cells { grid[origin.row + p.row][origin.col + p.col] = piece.color }
        tray[index] = nil
        placements += 1

        var result = Placement(rows: rows, cols: cols)
        for r in rows { for c in 0..<Self.size { result.cleared[Cell(row: r, col: c)] = grid[r][c] } }
        for c in cols { for r in 0..<Self.size { result.cleared[Cell(row: r, col: c)] = grid[r][c] } }
        for cell in result.cleared.keys { grid[cell.row][cell.col] = nil }

        result.points = piece.cells.count
        if result.lines > 0 {
            streak += 1
            result.points += 10 * result.lines * result.lines * streak
            linesCleared += result.lines
        } else {
            streak = 0
        }
        score += result.points

        if tray.allSatisfy({ $0 == nil }) { dealTray() }
        return result
    }
}

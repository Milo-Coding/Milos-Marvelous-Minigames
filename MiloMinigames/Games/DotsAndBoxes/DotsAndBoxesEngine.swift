import Foundation

/// Two-player Dots and Boxes on a `rows` x `cols` grid of boxes.
///
/// Lines are indexed: horizontal lines first, row by row (`(rows + 1) * cols`
/// of them), then vertical lines row by row (`rows * (cols + 1)`). Completing
/// a box scores it and gives the same player another turn.
struct DotsAndBoxesEngine: TwoPlayerEngine {
    typealias Move = Int
    typealias PlayerID = Int

    enum MoveError: Error, Equatable { case outOfRange, alreadyDrawn, gameFinished }

    /// The quick-pick board; anything else is a custom size.
    static let standardSize = 4
    static let minSize = 2
    /// Largest supported board: as many columns as stay comfortably tappable
    /// on a phone's width, and more rows since the screen is tall.
    static let maxRows = 10
    static let maxCols = 8

    let rows: Int
    let cols: Int
    /// Which player drew each line (nil = not drawn yet).
    private(set) var drawnBy: [Int?]
    /// Which player owns each box (nil = still open).
    private(set) var owners: [Int?]
    private(set) var currentPlayer = 0
    private(set) var lastMove: Int?

    init(rows: Int, cols: Int) {
        precondition((1...Self.maxRows).contains(rows) && (1...Self.maxCols).contains(cols))
        self.rows = rows
        self.cols = cols
        drawnBy = Array(repeating: nil, count: (rows + 1) * cols + rows * (cols + 1))
        owners = Array(repeating: nil, count: rows * cols)
    }

    var horizontalCount: Int { (rows + 1) * cols }
    var lineCount: Int { drawnBy.count }
    var isFinished: Bool { !owners.contains(nil) }
    var hasStarted: Bool { drawnBy.contains { $0 != nil } }

    func score(of player: Int) -> Int { owners.count { $0 == player } }

    /// nil while playing or on a tie.
    var winner: Int? {
        guard isFinished else { return nil }
        let (a, b) = (score(of: 0), score(of: 1))
        return a == b ? nil : (a > b ? 0 : 1)
    }

    /// A pencil stroke, or a pop for every box closed in a row.
    func moveSound(from old: Self) -> Sound {
        let closed = owners.count { $0 != nil } - old.owners.count { $0 != nil }
        return closed > 0 ? .pop(score(of: old.currentPlayer)) : .tap
    }

    func isDrawn(_ line: Int) -> Bool { drawnBy[line] != nil }

    func legalMoves() -> [Int] {
        isFinished ? [] : drawnBy.indices.filter { drawnBy[$0] == nil }
    }

    mutating func apply(_ move: Int) throws {
        try draw(move)
    }

    /// Draws a line and returns how many boxes it completed.
    @discardableResult
    mutating func draw(_ line: Int) throws -> Int {
        guard !isFinished else { throw MoveError.gameFinished }
        guard drawnBy.indices.contains(line) else { throw MoveError.outOfRange }
        guard drawnBy[line] == nil else { throw MoveError.alreadyDrawn }
        drawnBy[line] = currentPlayer
        lastMove = line
        var completed = 0
        for box in boxes(touching: line) where sidesDrawn(box) == 4 {
            owners[box] = currentPlayer
            completed += 1
        }
        if completed == 0 { currentPlayer = 1 - currentPlayer }
        return completed
    }

    // MARK: - Geometry

    func horizontalLine(row: Int, col: Int) -> Int { row * cols + col }
    func verticalLine(row: Int, col: Int) -> Int { horizontalCount + row * (cols + 1) + col }

    /// (isHorizontal, row, col) of a line. For horizontal lines `row` is in
    /// 0...rows; for vertical lines `col` is in 0...cols.
    func position(of line: Int) -> (horizontal: Bool, row: Int, col: Int) {
        if line < horizontalCount { return (true, line / cols, line % cols) }
        let v = line - horizontalCount
        return (false, v / (cols + 1), v % (cols + 1))
    }

    /// Top, bottom, left, right.
    func lines(ofBox box: Int) -> [Int] {
        let r = box / cols, c = box % cols
        return [horizontalLine(row: r, col: c), horizontalLine(row: r + 1, col: c),
                verticalLine(row: r, col: c), verticalLine(row: r, col: c + 1)]
    }

    func boxes(touching line: Int) -> [Int] {
        let p = position(of: line)
        if p.horizontal {
            return [p.row - 1, p.row].filter { (0..<rows).contains($0) }.map { $0 * cols + p.col }
        }
        return [p.col - 1, p.col].filter { (0..<cols).contains($0) }.map { p.row * cols + $0 }
    }

    func sidesDrawn(_ box: Int) -> Int {
        lines(ofBox: box).count { drawnBy[$0] != nil }
    }
}

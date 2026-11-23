import Foundation

/// Four in a Row: drop discs into a 7-column, 6-row grid; four in a line
/// (across, down, or diagonal) wins. Cells are indexed row-major with row 0
/// at the top. A move is a column. Seat 0 drops first.
struct FourInARowEngine: TwoPlayerEngine {
    typealias Move = Int
    typealias PlayerID = Int

    static let columns = 7
    static let rows = 6

    enum MoveError: Error, Equatable { case outOfRange, columnFull, gameFinished }

    /// Which seat's disc is in each cell (nil = empty).
    private(set) var cells: [Int?] = Array(repeating: nil, count: columns * rows)
    private(set) var currentPlayer = 0
    /// The cell the last disc landed in.
    private(set) var lastCell: Int?
    /// The four (or more) cells of the winning line, once someone wins.
    private(set) var winningCells: [Int]?

    init() {}

    static func index(row: Int, col: Int) -> Int { row * columns + col }

    var hasStarted: Bool { lastCell != nil }
    var winner: Int? { winningCells.flatMap { cells[$0[0]] } }
    var isFinished: Bool { winningCells != nil || !cells.contains(nil) }
    var discCount: Int { cells.count { $0 != nil } }

    /// The row a disc dropped in `col` would land in, or nil if it's full.
    func landingRow(_ col: Int) -> Int? {
        (0..<Self.rows).reversed().first { cells[Self.index(row: $0, col: col)] == nil }
    }

    func legalMoves() -> [Int] {
        isFinished ? [] : (0..<Self.columns).filter { landingRow($0) != nil }
    }

    mutating func apply(_ col: Int) throws {
        guard !isFinished else { throw MoveError.gameFinished }
        guard (0..<Self.columns).contains(col) else { throw MoveError.outOfRange }
        guard let row = landingRow(col) else { throw MoveError.columnFull }
        let cell = Self.index(row: row, col: col)
        cells[cell] = currentPlayer
        lastCell = cell
        winningCells = line(through: row, col)
        currentPlayer = 1 - currentPlayer
    }

    /// The longest line of 4+ through (row, col) made of that cell's seat.
    private func line(through row: Int, _ col: Int) -> [Int]? {
        let seat = cells[Self.index(row: row, col: col)]
        for (dr, dc) in [(0, 1), (1, 0), (1, 1), (1, -1)] {
            var run = [Self.index(row: row, col: col)]
            for sign in [1, -1] {
                var r = row + sign * dr, c = col + sign * dc
                while (0..<Self.rows).contains(r), (0..<Self.columns).contains(c), cells[Self.index(row: r, col: c)] == seat {
                    run.append(Self.index(row: r, col: c))
                    r += sign * dr
                    c += sign * dc
                }
            }
            if run.count >= 4 { return run.sorted() }
        }
        return nil
    }
}

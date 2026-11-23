import Foundation

/// Tic Tac Toe on a 3x3 grid. Cells are indexed row-major (0 is top-left).
/// Seat 0 plays X and moves first.
struct TicTacToeEngine: TwoPlayerEngine {
    typealias Move = Int
    typealias PlayerID = Int

    enum MoveError: Error, Equatable { case outOfRange, occupied, gameFinished }

    static let lines: [[Int]] = [
        [0, 1, 2], [3, 4, 5], [6, 7, 8],
        [0, 3, 6], [1, 4, 7], [2, 5, 8],
        [0, 4, 8], [2, 4, 6],
    ]

    /// Which seat marked each cell (nil = empty).
    private(set) var cells: [Int?] = Array(repeating: nil, count: 9)
    private(set) var currentPlayer = 0
    private(set) var lastMove: Int?

    init() {}

    /// A position from marks (for tests and the AI). X moves first, so it's
    /// X's turn when both have the same count.
    init(cells: [Int?]) {
        precondition(cells.count == 9)
        self.cells = cells
        currentPlayer = cells.count { $0 == 0 } > cells.count { $0 == 1 } ? 1 : 0
    }

    var hasStarted: Bool { cells.contains { $0 != nil } }

    /// The three cells of the winning line, if there is one.
    var winningLine: [Int]? {
        Self.lines.first { line in
            guard let p = cells[line[0]] else { return false }
            return cells[line[1]] == p && cells[line[2]] == p
        }
    }

    var winner: Int? { winningLine.flatMap { cells[$0[0]] } }
    var isFinished: Bool { winningLine != nil || !cells.contains(nil) }

    func legalMoves() -> [Int] {
        isFinished ? [] : cells.indices.filter { cells[$0] == nil }
    }

    mutating func apply(_ move: Int) throws {
        guard !isFinished else { throw MoveError.gameFinished }
        guard cells.indices.contains(move) else { throw MoveError.outOfRange }
        guard cells[move] == nil else { throw MoveError.occupied }
        cells[move] = currentPlayer
        lastMove = move
        currentPlayer = 1 - currentPlayer
    }
}

import Foundation

enum SudokuDifficulty: String, CaseIterable, Codable, Sendable, Identifiable {
    case easy, medium, hard, expert

    var id: String { rawValue }
    var title: String { rawValue.capitalized }

    /// Generator removes clues until it reaches this count (or can't remove
    /// more without losing a unique solution).
    var targetClues: Int {
        switch self {
        case .easy: 40
        case .medium: 32
        case .hard: 26
        case .expert: 24
        }
    }
}

/// Single-player Sudoku. Cells are indexed 0..<81, row-major; 0 means empty.
struct SudokuEngine: TurnBasedEngine {
    enum Move: Codable, Hashable, Sendable {
        case place(cell: Int, digit: Int)
        case clear(cell: Int)
        case toggleNote(cell: Int, digit: Int)
    }

    enum MoveError: Error, Equatable {
        case cellOutOfRange, digitOutOfRange, givenCell, cellFilled, gameFinished
    }

    let difficulty: SudokuDifficulty
    let givens: [Int]
    let solution: [Int]
    private(set) var values: [Int]
    private(set) var notes: [Set<Int>]
    private(set) var mistakes = 0
    /// What each move changed, newest last. Optional so older saves load.
    private var history: [[Change]]?

    /// A cell as it was before a move.
    private struct Change: Codable, Equatable {
        var cell: Int
        var value: Int
        var notes: Set<Int>
    }

    init(difficulty: SudokuDifficulty, givens: [Int], solution: [Int]) {
        precondition(givens.count == 81 && solution.count == 81)
        self.difficulty = difficulty
        self.givens = givens
        self.solution = solution
        self.values = givens
        self.notes = Array(repeating: [], count: 81)
    }

    var currentPlayer: Int { 0 }
    var isFinished: Bool { values == solution }

    func isGiven(_ cell: Int) -> Bool { givens[cell] != 0 }

    /// True when the cell's value repeats in its row, column, or box.
    func hasConflict(at cell: Int) -> Bool {
        let v = values[cell]
        guard v != 0 else { return false }
        return Self.peers[cell].contains { values[$0] == v }
    }

    /// How many of `digit` are correctly placed (9 means that digit is done).
    func correctCount(of digit: Int) -> Int {
        (0..<81).reduce(0) { $0 + (values[$1] == digit && solution[$1] == digit ? 1 : 0) }
    }

    func legalMoves() -> [Move] {
        guard !isFinished else { return [] }
        var moves: [Move] = []
        for cell in 0..<81 where !isGiven(cell) {
            for d in 1...9 { moves.append(.place(cell: cell, digit: d)) }
            if values[cell] != 0 || !notes[cell].isEmpty { moves.append(.clear(cell: cell)) }
            if values[cell] == 0 {
                for d in 1...9 { moves.append(.toggleNote(cell: cell, digit: d)) }
            }
        }
        return moves
    }

    mutating func apply(_ move: Move) throws {
        guard !isFinished else { throw MoveError.gameFinished }
        let old = (values, notes)
        switch move {
        case let .place(cell, digit):
            try validate(cell: cell, digit: digit)
            values[cell] = digit
            notes[cell] = []
            if digit == solution[cell] {
                for p in Self.peers[cell] { notes[p].remove(digit) }
            } else {
                mistakes += 1
            }
        case let .clear(cell):
            try validate(cell: cell, digit: 1)
            values[cell] = 0
            notes[cell] = []
        case let .toggleNote(cell, digit):
            try validate(cell: cell, digit: digit)
            guard values[cell] == 0 else { throw MoveError.cellFilled }
            if notes[cell].contains(digit) { notes[cell].remove(digit) } else { notes[cell].insert(digit) }
        }
        let changes = (0..<81).filter { values[$0] != old.0[$0] || notes[$0] != old.1[$0] }.map { Change(cell: $0, value: old.0[$0], notes: old.1[$0]) }
        if !changes.isEmpty { history = (history ?? []) + [changes] }
    }

    var canUndo: Bool { !isFinished && !(history ?? []).isEmpty }

    /// Takes back the last move. Its mistake still counts.
    mutating func undo() {
        guard canUndo, let changes = history?.popLast() else { return }
        for c in changes {
            values[c.cell] = c.value
            notes[c.cell] = c.notes
        }
    }

    /// The rows, columns and boxes through a cell that are now filled in right.
    func completedGroups(through cell: Int) -> [[Int]] {
        Self.groups.filter { $0.contains(cell) && $0.allSatisfy { values[$0] == solution[$0] } }
    }

    /// All 9 rows, 9 columns and 9 boxes.
    static let groups: [[Int]] = {
        var all: [[Int]] = []
        for i in 0..<9 {
            let corner = i / 3 * 27 + i % 3 * 3
            all.append((0..<9).map { k in i * 9 + k })
            all.append((0..<9).map { k in k * 9 + i })
            all.append((0..<9).map { k in corner + k / 3 * 9 + k % 3 })
        }
        return all
    }()

    private func validate(cell: Int, digit: Int) throws {
        guard (0..<81).contains(cell) else { throw MoveError.cellOutOfRange }
        guard (1...9).contains(digit) else { throw MoveError.digitOutOfRange }
        guard !isGiven(cell) else { throw MoveError.givenCell }
    }

    /// For each cell, the 20 other cells sharing its row, column, or box.
    static let peers: [[Int]] = (0..<81).map { cell in
        let r = cell / 9, c = cell % 9, br = r / 3 * 3, bc = c / 3 * 3
        var set = Set<Int>()
        for i in 0..<9 {
            set.insert(r * 9 + i)
            set.insert(i * 9 + c)
            set.insert((br + i / 3) * 9 + bc + i % 3)
        }
        set.remove(cell)
        return set.sorted()
    }
}

// MARK: - Generation

extension SudokuEngine {
    /// Builds a puzzle with exactly one solution. Same seed -> same puzzle.
    /// An Expert puzzle can't be solved by looking for single digits alone.
    static func generate(difficulty: SudokuDifficulty, seed: UInt64) -> SudokuEngine {
        var rng = SeededGenerator(seed: seed)
        while true {
            let puzzle = dig(difficulty, rng: &rng)
            if difficulty != .expert || !SudokuSolver.yieldsToSingles(puzzle.givens) { return puzzle }
        }
    }

    private static func dig(_ difficulty: SudokuDifficulty, rng: inout SeededGenerator) -> SudokuEngine {
        var grid = [Int](repeating: 0, count: 81)
        _ = SudokuSolver.fill(&grid, rng: &rng)
        let solution = grid
        var clues = 81
        for cell in Array(0..<81).shuffled(using: &rng) {
            guard clues > difficulty.targetClues else { break }
            let saved = grid[cell]
            grid[cell] = 0
            if SudokuSolver.countSolutions(grid, limit: 2) == 1 {
                clues -= 1
            } else {
                grid[cell] = saved
            }
        }
        return SudokuEngine(difficulty: difficulty, givens: grid, solution: solution)
    }
}

enum SudokuSolver {
    /// Bitmask of digits (bits 1...9) that can legally go in `cell`.
    static func candidates(_ g: [Int], _ cell: Int) -> Int {
        var used = 0
        for p in SudokuEngine.peers[cell] { used |= 1 << g[p] }
        return ~used & 0b11_1111_1110
    }

    /// Fills empty cells with a random valid completion. Returns false if none exists.
    static func fill(_ g: inout [Int], rng: inout SeededGenerator) -> Bool {
        guard let cell = g.firstIndex(of: 0) else { return true }
        let mask = candidates(g, cell)
        for d in Array(1...9).shuffled(using: &rng) where mask & (1 << d) != 0 {
            g[cell] = d
            if fill(&g, rng: &rng) { return true }
        }
        g[cell] = 0
        return false
    }

    /// Whether a puzzle falls to the two easiest steps, over and over: a cell
    /// with one digit left, or a digit with one cell left in a row, column or box.
    static func yieldsToSingles(_ g: [Int]) -> Bool {
        var g = g
        while let empty = g.firstIndex(of: 0).map({ _ in g.indices.filter { g[$0] == 0 } }) {
            let options = Dictionary(uniqueKeysWithValues: empty.map { ($0, candidates(g, $0)) })
            if let (cell, mask) = options.first(where: { $0.value.nonzeroBitCount == 1 }) {
                g[cell] = mask.trailingZeroBitCount
                continue
            }
            let hidden = SudokuEngine.groups.lazy.compactMap { group -> (Int, Int)? in
                for d in 1...9 {
                    let spots = group.filter { (options[$0] ?? 0) & (1 << d) != 0 }
                    if spots.count == 1 { return (spots[0], d) }
                }
                return nil
            }.first
            guard let (cell, d) = hidden else { return false }
            g[cell] = d
        }
        return true
    }

    /// Counts solutions, stopping early once `limit` is reached.
    static func countSolutions(_ g: [Int], limit: Int) -> Int {
        var g = g
        var count = 0
        search(&g, &count, limit)
        return count
    }

    private static func search(_ g: inout [Int], _ count: inout Int, _ limit: Int) {
        var best = -1, bestMask = 0, bestCount = 10
        for i in 0..<81 where g[i] == 0 {
            let m = candidates(g, i)
            let n = m.nonzeroBitCount
            if n == 0 { return }
            if n < bestCount {
                best = i; bestMask = m; bestCount = n
                if n == 1 { break }
            }
        }
        guard best >= 0 else { count += 1; return }
        for d in 1...9 where bestMask & (1 << d) != 0 {
            g[best] = d
            search(&g, &count, limit)
            if count >= limit { break }
        }
        g[best] = 0
    }
}

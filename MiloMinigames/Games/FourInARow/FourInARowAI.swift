import Foundation

/// Computer opponent, searching with bitboards.
/// - Easy: takes a win, otherwise any column (favoring the middle).
/// - Medium: looks 4 discs ahead.
/// - Hard: looks as far ahead as a fixed amount of work allows (usually
///   8+ discs), deepening one disc at a time.
enum FourInARowAI {
    /// Positions Hard may visit per move, so it answers quickly even in a
    /// Debug build.
    static let hardBudget = 60_000

    static func move(in engine: FourInARowEngine, level: AILevel, seed: UInt64) -> Int {
        var rng = SeededGenerator(seed: seed)
        let board = Board(engine)
        let moves = board.moves()
        precondition(!moves.isEmpty, "No moves left")

        if let win = moves.first(where: { board.wins(with: $0) }) { return win }

        switch level {
        case .easy:
            // Weighted toward the middle columns, like a casual player.
            let weights = moves.map { 4 - abs($0 - 3) }
            var pick = Int.random(in: 0..<weights.reduce(0, +), using: &rng)
            for (m, w) in zip(moves, weights) {
                if pick < w { return m }
                pick -= w
            }
            return moves[0]
        case .medium:
            var search = Search(limit: .max)
            return search.best(board, depth: 4, rng: &rng)!
        case .hard:
            var choice = moves[0]
            var search = Search(limit: hardBudget)
            for depth in 2...42 - board.discs {
                var attempt = rng
                guard let m = search.best(board, depth: depth, rng: &attempt) else { break }
                choice = m
                rng = attempt
            }
            return choice
        }
    }

    static let winScore = 1_000_000

    struct Search {
        let limit: Int
        var nodes = 0
        var outOfTime: Bool { nodes > limit }

        /// The best column at `depth`, or nil if the budget ran out first.
        mutating func best(_ board: Board, depth: Int, rng: inout SeededGenerator) -> Int? {
            var scored: [(Int, Int)] = []
            for m in Board.order where board.canPlay(m) {
                var next = board
                next.play(m)
                scored.append((m, -negamax(next, depth: depth - 1, alpha: -Int.max, beta: Int.max)))
                if outOfTime { return nil }
            }
            let top = scored.map(\.1).max()!
            // Ties go to a random column among the best, so games vary.
            return scored.filter { $0.1 == top }.map(\.0).randomElement(using: &rng)!
        }

        /// Score for the side to move. Wins sooner score higher.
        mutating func negamax(_ board: Board, depth: Int, alpha: Int, beta: Int) -> Int {
            nodes += 1
            if Board.hasFour(board.opponent) { return -winScore - depth }
            if board.isFull { return 0 }
            if depth == 0 || outOfTime { return board.evaluate() }
            var alpha = alpha
            var best = -Int.max
            for m in Board.order where board.canPlay(m) {
                var next = board
                next.play(m)
                let score = -negamax(next, depth: depth - 1, alpha: -beta, beta: -alpha)
                best = max(best, score)
                alpha = max(alpha, score)
                if alpha >= beta { break }
            }
            return best
        }
    }

    /// Bitboard position: bit `col * 7 + row` (row 0 at the bottom), one spare
    /// bit on top of each column so lines don't wrap.
    struct Board {
        /// Discs of the side to move.
        var current: UInt64 = 0
        /// Every disc on the board.
        var mask: UInt64 = 0

        /// Middle columns first: better moves first means faster pruning.
        static let order = [3, 2, 4, 1, 5, 0, 6]

        static func bottom(_ col: Int) -> UInt64 { 1 << UInt64(col * 7) }
        static func top(_ col: Int) -> UInt64 { 1 << UInt64(col * 7 + 5) }
        static func column(_ col: Int) -> UInt64 { 0b111111 << UInt64(col * 7) }

        init(_ e: FourInARowEngine) {
            for col in 0..<7 {
                for row in 0..<6 {
                    guard let seat = e.cells[FourInARowEngine.index(row: 5 - row, col: col)] else { continue }
                    let bit = UInt64(1) << UInt64(col * 7 + row)
                    mask |= bit
                    if seat == e.currentPlayer { current |= bit }
                }
            }
        }

        var opponent: UInt64 { current ^ mask }
        var discs: Int { mask.nonzeroBitCount }
        var isFull: Bool { discs == 42 }
        func canPlay(_ col: Int) -> Bool { mask & Self.top(col) == 0 }
        func moves() -> [Int] { (0..<7).filter(canPlay) }

        mutating func play(_ col: Int) {
            current ^= mask
            mask |= mask + Self.bottom(col)
        }

        func wins(with col: Int) -> Bool {
            Self.hasFour(current | ((mask + Self.bottom(col)) & Self.column(col)))
        }

        static func hasFour(_ b: UInt64) -> Bool {
            for shift: UInt64 in [1, 7, 6, 8] {
                let m = b & (b >> shift)
                if m & (m >> (2 * shift)) != 0 { return true }
            }
            return false
        }

        /// Every 4-cell line on the board, as a bit mask.
        static let windows: [UInt64] = {
            var result: [UInt64] = []
            for col in 0..<7 {
                for row in 0..<6 {
                    for (dc, dr) in [(1, 0), (0, 1), (1, 1), (1, -1)] {
                        let cells = (0..<4).map { (col + $0 * dc, row + $0 * dr) }
                        guard cells.allSatisfy({ (0..<7).contains($0.0) && (0..<6).contains($0.1) }) else { continue }
                        result.append(cells.reduce(0) { $0 | UInt64(1) << UInt64($1.0 * 7 + $1.1) })
                    }
                }
            }
            return result
        }()

        static let centerColumn: UInt64 = column(3)

        /// Open lines with 2 or 3 of one side's discs, plus the center column.
        func evaluate() -> Int {
            let mine = current, other = opponent
            var score = 3 * ((mine & Self.centerColumn).nonzeroBitCount - (other & Self.centerColumn).nonzeroBitCount)
            for w in Self.windows {
                let a = (mine & w).nonzeroBitCount, b = (other & w).nonzeroBitCount
                if b == 0 { score += a == 3 ? 50 : a == 2 ? 5 : 0 }
                if a == 0 { score -= b == 3 ? 50 : b == 2 ? 5 : 0 }
            }
            return score
        }
    }
}

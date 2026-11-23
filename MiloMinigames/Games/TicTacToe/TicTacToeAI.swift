import Foundation

/// Computer opponent.
/// - Easy: wins when it can, otherwise plays anywhere.
/// - Medium: wins when it can, blocks a win, otherwise plays anywhere.
/// - Hard: perfect play (full search), so it never loses.
enum TicTacToeAI {
    static func move(in engine: TicTacToeEngine, level: AILevel, seed: UInt64) -> Int {
        var rng = SeededGenerator(seed: seed)
        let moves = engine.legalMoves()
        precondition(!moves.isEmpty, "No moves left")
        let me = engine.currentPlayer

        func winning(for seat: Int) -> Int? {
            moves.first { m in
                var cells = engine.cells
                cells[m] = seat
                return TicTacToeEngine(cells: cells).winner == seat
            }
        }

        switch level {
        case .easy:
            return winning(for: me) ?? moves.randomElement(using: &rng)!
        case .medium:
            return winning(for: me) ?? winning(for: 1 - me) ?? moves.randomElement(using: &rng)!
        case .hard:
            // Among the best moves, pick at random so games vary.
            let scored = moves.map { m -> (Int, Int) in
                var next = engine
                try! next.apply(m)
                return (m, -negamax(next))
            }
            let best = scored.map(\.1).max()!
            return scored.filter { $0.1 == best }.map(\.0).randomElement(using: &rng)!
        }
    }

    /// Score for the side to move: +10 - depth for a win, 0 for a draw.
    /// Quicker wins (and slower losses) score better.
    static func negamax(_ engine: TicTacToeEngine, depth: Int = 0) -> Int {
        if let w = engine.winner { return w == engine.currentPlayer ? 10 - depth : depth - 10 }
        if engine.isFinished { return 0 }
        var best = Int.min
        for m in engine.legalMoves() {
            var next = engine
            try! next.apply(m)
            best = max(best, -negamax(next, depth: depth + 1))
        }
        return best
    }
}

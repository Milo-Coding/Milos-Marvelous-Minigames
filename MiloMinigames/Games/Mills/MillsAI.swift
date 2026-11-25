import Foundation

/// Computer opponent.
/// - Easy: forms a Mill about half the time it can, otherwise plays anywhere.
/// - Medium: looks one full turn ahead (its move and your reply).
/// - Hard: looks as far ahead as a fixed amount of work allows.
enum MillsAI {
    typealias Engine = MillsEngine

    static let hardBudget = 10_000
    static let winScore = 1_000_000

    static func move(in engine: Engine, level: AILevel, seed: UInt64) -> Engine.Move {
        var rng = SeededGenerator(seed: seed)
        let moves = engine.legalMoves()
        precondition(!moves.isEmpty, "No moves left")
        switch level {
        case .easy:
            let mills = moves.filter { $0.remove != nil }
            if !mills.isEmpty, Bool.random(using: &rng) { return mills.randomElement(using: &rng)! }
            return moves.randomElement(using: &rng)!
        case .medium:
            var search = Search(limit: .max)
            return search.best(engine, moves: moves, depth: 2, rng: &rng)!
        case .hard:
            var choice = moves.randomElement(using: &rng)!
            var search = Search(limit: hardBudget)
            for depth in 1...8 {
                var attempt = rng
                guard let m = search.best(engine, moves: moves, depth: depth, rng: &attempt) else { break }
                choice = m
                rng = attempt
            }
            return choice
        }
    }

    struct Search {
        let limit: Int
        var nodes = 0
        var outOfTime: Bool { nodes > limit }

        mutating func best(_ engine: Engine, moves: [Engine.Move], depth: Int, rng: inout SeededGenerator) -> Engine.Move? {
            var scored: [(Engine.Move, Int)] = []
            for m in ordered(moves) {
                var next = engine
                try! next.apply(m)
                scored.append((m, -negamax(next, depth: depth - 1, alpha: -Int.max, beta: Int.max)))
                if outOfTime { return nil }
            }
            let top = scored.map(\.1).max()!
            return scored.filter { $0.1 == top }.map(\.0).randomElement(using: &rng)!
        }

        /// Score for the side to move.
        mutating func negamax(_ engine: Engine, depth: Int, alpha: Int, beta: Int) -> Int {
            nodes += 1
            if let w = engine.winner { return w == engine.currentPlayer ? winScore + depth : -winScore - depth }
            // A draw offer counts as a draw: the computer always accepts one.
            if engine.isFinished || engine.isDrawOffered { return 0 }
            if depth == 0 || outOfTime { return evaluate(engine) }
            var alpha = alpha
            var best = -Int.max
            for m in ordered(engine.legalMoves()) {
                var next = engine
                try! next.apply(m)
                let score = -negamax(next, depth: depth - 1, alpha: -beta, beta: -alpha)
                best = max(best, score)
                alpha = max(alpha, score)
                if alpha >= beta { break }
            }
            return best
        }

        /// Captures first: better moves first means faster pruning.
        private func ordered(_ moves: [Engine.Move]) -> [Engine.Move] {
            moves.filter { $0.remove != nil } + moves.filter { $0.remove == nil }
        }
    }

    /// Material first, then Mills, nearly-made Mills, and room to move.
    static func evaluate(_ e: Engine) -> Int {
        let me = e.currentPlayer, them = 1 - me
        func side(_ s: Int) -> Int {
            var score = 100 * (e.onBoard(s) + e.inHand[s])
            for line in Engine.mills {
                let mine = line.count { e.points[$0] == s }
                let empty = line.count { e.points[$0] == nil }
                if mine == 3 { score += 12 }
                if mine == 2, empty == 1 { score += 6 }
            }
            if !e.isPlacing(s) { score += 2 * min(e.plainMoves(for: s).count, 12) }
            return score
        }
        return side(me) - side(them)
    }
}

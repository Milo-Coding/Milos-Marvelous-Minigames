import Foundation

enum DotsAndBoxesAILevel: String, CaseIterable, Codable, Sendable, Identifiable {
    case easy, medium, hard
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
}

/// Computer opponent.
/// - Easy: grabs a box about half the time, otherwise plays anywhere.
/// - Medium: always grabs boxes, avoids handing over a box while it can, and
///   when forced gives away as little as possible.
/// - Hard: like Medium, plus an exact search of the endgame (including
///   giving up two boxes on purpose to keep control of the long chains).
struct DotsAndBoxesAI: Player {
    typealias Engine = DotsAndBoxesEngine

    let level: DotsAndBoxesAILevel
    let seed: UInt64

    /// Exact search kicks in once this few lines remain.
    static let searchThreshold = 18
    /// Search gives up (and falls back to heuristics) past this many positions.
    static let searchBudget = 300_000

    func chooseMove(in engine: DotsAndBoxesEngine) async -> Int {
        move(in: engine)
    }

    func move(in engine: DotsAndBoxesEngine) -> Int {
        let board = Board(engine)
        var rng = SeededGenerator(seed: seed ^ UInt64(truncatingIfNeeded: board.drawn.hashValue))
        let open = board.openLines
        precondition(!open.isEmpty, "No moves left")
        let captures = open.filter { board.completes($0) > 0 }

        switch level {
        case .easy:
            if !captures.isEmpty, Bool.random(using: &rng) { return captures.randomElement(using: &rng)! }
            return open.randomElement(using: &rng)!
        case .medium:
            return heuristicMove(board, open: open, captures: captures, rng: &rng)
        case .hard:
            if open.count <= Self.searchThreshold {
                var search = Search(board: board, budget: Self.searchBudget)
                if let best = search.bestMove() { return best }
            }
            return heuristicMove(board, open: open, captures: captures, rng: &rng)
        }
    }

    private func heuristicMove(_ board: Board, open: [Int], captures: [Int], rng: inout SeededGenerator) -> Int {
        if let take = captures.randomElement(using: &rng) { return take }
        let safe = open.filter { !board.givesBox($0) }
        if let move = safe.randomElement(using: &rng) { return move }
        // Every move hands something over: give away the fewest boxes.
        let costs = open.map { ($0, board.boxesConceded(by: $0)) }
        let least = costs.map(\.1).min()!
        return costs.filter { $0.1 == least }.randomElement(using: &rng)!.0
    }
}

// MARK: - Lookahead board

extension DotsAndBoxesAI {
    /// Lines drawn plus how many sides each box has, so "does this give a box
    /// away" checks are cheap on any board size.
    struct Board {
        let lineCount: Int
        let linesOfBox: [[Int]]
        let boxesOfLine: [[Int]]
        private(set) var drawn: [Bool]
        private(set) var sides: [Int]

        init(_ e: DotsAndBoxesEngine) {
            lineCount = e.lineCount
            linesOfBox = (0..<(e.rows * e.cols)).map { e.lines(ofBox: $0) }
            boxesOfLine = (0..<e.lineCount).map { e.boxes(touching: $0) }
            drawn = (0..<e.lineCount).map { e.isDrawn($0) }
            sides = (0..<(e.rows * e.cols)).map { e.sidesDrawn($0) }
        }

        var openLines: [Int] { (0..<lineCount).filter { !drawn[$0] } }

        mutating func draw(_ line: Int) {
            guard !drawn[line] else { return }
            drawn[line] = true
            for box in boxesOfLine[line] { sides[box] += 1 }
        }

        /// Boxes that drawing `line` would complete.
        func completes(_ line: Int) -> Int {
            boxesOfLine[line].count { sides[$0] == 3 }
        }

        /// Drawing `line` leaves some box with three sides for the opponent.
        func givesBox(_ line: Int) -> Bool {
            boxesOfLine[line].contains { sides[$0] == 2 }
        }

        /// Boxes the opponent can grab in a row after we draw `line` without
        /// scoring (greedy chain capture).
        func boxesConceded(by line: Int) -> Int {
            var b = self
            b.draw(line)
            var taken = 0
            while let box = b.sides.firstIndex(of: 3) {
                let missing = b.linesOfBox[box].first { !b.drawn[$0] }!
                taken += b.completes(missing)
                b.draw(missing)
            }
            return taken
        }
    }

    /// Exact negamax over the remaining lines with a transposition table.
    /// Value = boxes the player to move will net from here (theirs - opponent's).
    /// The drawn-lines mask fully determines the position, so it is the key.
    /// Only the still-open lines take part, renumbered 0..<n so the position
    /// fits a 64-bit mask whatever the board size.
    struct Search {
        private var drawn: UInt64 = 0
        private let full: UInt64
        /// Engine line index for each search bit.
        private let lineOfBit: [Int]
        /// Per box touched by an open line: the bits of its open lines.
        private let boxMasks: [UInt64]
        /// Up to two boxes per open line; -1 when there's no box there.
        private let boxA: [Int]
        private let boxB: [Int]
        private let budget: Int
        private var memo: [UInt64: Int] = [:]
        private var nodes = 0
        private var aborted = false

        init(board: Board, budget: Int) {
            let open = board.openLines
            precondition(open.count <= 64, "Search needs 64 or fewer open lines")
            lineOfBit = open
            full = open.count == 64 ? .max : (UInt64(1) << UInt64(open.count)) - 1
            let bitOfLine = Dictionary(uniqueKeysWithValues: open.enumerated().map { ($1, $0) })
            let boxes = Array(Set(open.flatMap { board.boxesOfLine[$0] })).sorted()
            let slot = Dictionary(uniqueKeysWithValues: boxes.enumerated().map { ($1, $0) })
            boxMasks = boxes.map { box in
                board.linesOfBox[box].reduce(UInt64(0)) { mask, line in
                    bitOfLine[line].map { mask | (UInt64(1) << UInt64($0)) } ?? mask
                }
            }
            boxA = open.map { line in board.boxesOfLine[line].first.map { slot[$0]! } ?? -1 }
            boxB = open.map { line in board.boxesOfLine[line].count > 1 ? slot[board.boxesOfLine[line][1]]! : -1 }
            self.budget = budget
            memo.reserveCapacity(min(budget, 1 << 16))
        }

        mutating func bestMove() -> Int? {
            var best: (move: Int, value: Int)?
            var open = ~drawn & full
            while open != 0 {
                let line = open.trailingZeroBitCount
                open &= open - 1
                let v = value(after: line)
                if aborted { return nil }
                if best == nil || v > best!.value { best = (line, v) }
            }
            return best.map { lineOfBit[$0.move] }
        }

        private func gained(by line: Int, after: UInt64) -> Int {
            var n = 0
            if boxA[line] >= 0, boxMasks[boxA[line]] & ~after == 0 { n += 1 }
            if boxB[line] >= 0, boxMasks[boxB[line]] & ~after == 0 { n += 1 }
            return n
        }

        private mutating func value(after line: Int) -> Int {
            let saved = drawn
            drawn |= UInt64(1) << UInt64(line)
            let g = gained(by: line, after: drawn)
            let rest = negamax()
            drawn = saved
            return g > 0 ? g + rest : -rest
        }

        private mutating func negamax() -> Int {
            var open = ~drawn & full
            if open == 0 { return 0 }
            if let v = memo[drawn] { return v }
            nodes += 1
            if nodes > budget { aborted = true; return 0 }
            var best = Int.min
            while open != 0 {
                let line = open.trailingZeroBitCount
                open &= open - 1
                best = max(best, value(after: line))
                if aborted { return 0 }
            }
            memo[drawn] = best
            return best
        }
    }
}

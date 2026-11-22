import Foundation

enum MatchThreeDifficulty: String, CaseIterable, Codable, Sendable, Identifiable {
    case easy, medium, hard

    var id: String { rawValue }
    var title: String { rawValue.capitalized }

    var moves: Int {
        switch self {
        case .easy: 30
        case .medium: 25
        case .hard: 20
        }
    }

    var targetScore: Int {
        switch self {
        case .easy: 1800
        case .medium: 2500
        case .hard: 3000
        }
    }
}

/// Single-player swap-to-match puzzle on an 8x8 board. Cells are indexed
/// row-major (0 is top-left). Swapping two adjacent gems must line up 3+ of a
/// kind; matches clear, gems fall, new gems drop in, and cascades score more.
struct MatchThreeEngine: TurnBasedEngine {
    static let size = 8
    static let kinds = 6
    static let pointsPerGem = 10

    struct Gem: Codable, Hashable, Sendable, Identifiable {
        let id: Int
        let kind: Int
    }

    /// An unordered swap of two adjacent cells.
    struct Move: Codable, Hashable, Sendable {
        let a: Int
        let b: Int
        init(_ x: Int, _ y: Int) { a = min(x, y); b = max(x, y) }
    }

    enum MoveError: Error, Equatable {
        case outOfRange, notAdjacent, noMatch, gameFinished
    }

    /// One frame of a move's resolution, for the UI to animate.
    struct Step: Sendable, Equatable {
        enum Kind: Sendable, Equatable { case swap, clear, fall, shuffle }
        let kind: Kind
        let board: [Gem?]
        let score: Int
    }

    let difficulty: MatchThreeDifficulty
    private(set) var board: [Gem]
    private(set) var score = 0
    private(set) var movesLeft: Int
    private var rng: SeededGenerator
    private var nextID = 0

    init(difficulty: MatchThreeDifficulty, seed: UInt64) {
        self.difficulty = difficulty
        self.movesLeft = difficulty.moves
        self.rng = SeededGenerator(seed: seed)
        self.board = []
        self.board = makeStableBoard()
    }

    var currentPlayer: Int { 0 }
    var didWin: Bool { score >= difficulty.targetScore }
    var isFinished: Bool { didWin || movesLeft == 0 }

    func legalMoves() -> [Move] {
        guard !isFinished else { return [] }
        return Self.validSwaps(in: board.map(Optional.some))
    }

    mutating func apply(_ move: Move) throws {
        _ = try applyRecordingSteps(move)
    }

    /// Applies `move` and returns each intermediate board so the UI can
    /// animate the swap, clears, falls, and any reshuffle.
    mutating func applyRecordingSteps(_ move: Move) throws -> [Step] {
        guard !isFinished else { throw MoveError.gameFinished }
        let n = Self.size * Self.size
        guard (0..<n).contains(move.a), (0..<n).contains(move.b) else { throw MoveError.outOfRange }
        guard Self.areAdjacent(move.a, move.b) else { throw MoveError.notAdjacent }

        var cells: [Gem?] = board
        cells.swapAt(move.a, move.b)
        guard !Self.matches(in: cells).isEmpty else { throw MoveError.noMatch }

        var steps = [Step(kind: .swap, board: cells, score: score)]
        var cascade = 1
        while true {
            let matched = Self.matches(in: cells)
            if matched.isEmpty { break }
            score += matched.count * Self.pointsPerGem * cascade
            for i in matched { cells[i] = nil }
            steps.append(Step(kind: .clear, board: cells, score: score))
            dropAndRefill(&cells)
            steps.append(Step(kind: .fall, board: cells, score: score))
            cascade += 1
        }
        board = cells.map { $0! }
        movesLeft -= 1

        if !isFinished && legalMoves().isEmpty {
            reshuffle()
            steps.append(Step(kind: .shuffle, board: board, score: score))
        }
        return steps
    }

    // MARK: - Board rules

    static func areAdjacent(_ a: Int, _ b: Int) -> Bool {
        let (ra, ca, rb, cb) = (a / size, a % size, b / size, b % size)
        return abs(ra - rb) + abs(ca - cb) == 1
    }

    /// Cells that are part of a horizontal or vertical run of 3+ of one kind.
    static func matches(in cells: [Gem?]) -> Set<Int> {
        var result = Set<Int>()
        for line in 0..<size {
            for horizontal in [true, false] {
                var runStart = 0
                for k in 1...size {
                    let idx = { (k: Int) in horizontal ? line * size + k : k * size + line }
                    let same = k < size && cells[idx(k)] != nil && cells[idx(k)]?.kind == cells[idx(runStart)]?.kind
                    if !same {
                        if k - runStart >= 3, cells[idx(runStart)] != nil {
                            for j in runStart..<k { result.insert(idx(j)) }
                        }
                        runStart = k
                    }
                }
            }
        }
        return result
    }

    static func validSwaps(in cells: [Gem?]) -> [Move] {
        var moves: [Move] = []
        var work = cells
        for i in 0..<(size * size) {
            for j in [i + 1, i + size] where j < size * size && areAdjacent(i, j) {
                work.swapAt(i, j)
                if !matches(in: work).isEmpty { moves.append(Move(i, j)) }
                work.swapAt(i, j)
            }
        }
        return moves
    }

    // MARK: - Generation

    private mutating func newGem(kind: Int? = nil) -> Gem {
        defer { nextID += 1 }
        return Gem(id: nextID, kind: kind ?? Int.random(in: 0..<Self.kinds, using: &rng))
    }

    /// A full board with no ready-made matches and at least one valid swap.
    private mutating func makeStableBoard() -> [Gem] {
        while true {
            var kinds = [Int](repeating: -1, count: Self.size * Self.size)
            for i in kinds.indices {
                let r = i / Self.size, c = i % Self.size
                var allowed = Array(0..<Self.kinds)
                if c >= 2, kinds[i - 1] == kinds[i - 2] { allowed.removeAll { $0 == kinds[i - 1] } }
                if r >= 2, kinds[i - Self.size] == kinds[i - 2 * Self.size] { allowed.removeAll { $0 == kinds[i - Self.size] } }
                kinds[i] = allowed.randomElement(using: &rng)!
            }
            let cells: [Gem?] = kinds.map { Gem(id: 0, kind: $0) }
            if !Self.validSwaps(in: cells).isEmpty {
                return kinds.map { newGem(kind: $0) }
            }
        }
    }

    /// Gems fall to fill gaps; new gems drop in from the top.
    private mutating func dropAndRefill(_ cells: inout [Gem?]) {
        let s = Self.size
        for c in 0..<s {
            let column = (0..<s).compactMap { cells[$0 * s + c] }
            let missing = s - column.count
            for r in 0..<s {
                cells[r * s + c] = r < missing ? newGem() : column[r - missing]
            }
        }
    }

    /// Rearranges the current gems (keeping identities) until the board has
    /// no matches and at least one valid swap.
    private mutating func reshuffle() {
        var gems = board
        repeat {
            gems.shuffle(using: &rng)
        } while !Self.matches(in: gems).isEmpty || Self.validSwaps(in: gems).isEmpty
        board = gems
    }
}

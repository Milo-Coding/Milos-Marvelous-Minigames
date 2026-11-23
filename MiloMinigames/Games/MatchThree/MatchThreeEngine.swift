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
        case .easy: 2000
        case .medium: 2800
        case .hard: 3350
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

    /// Powerups, earned by bigger matches.
    enum Special: String, Codable, Hashable, Sendable {
        /// From a horizontal 4-in-a-row; clears its row.
        case rowClearer
        /// From a vertical 4-in-a-row; clears its column.
        case columnClearer
        /// From an L or T shaped match; clears the 3x3 around it.
        case bomb
        /// From a 5-in-a-row; swap with a gem to clear every gem of its kind.
        /// Has no kind of its own, so it never takes part in matches.
        case colorClearer
    }

    struct Gem: Codable, Hashable, Sendable, Identifiable {
        let id: Int
        let kind: Int
        /// Optional so saves from before powerups still load.
        let special: Special?

        init(id: Int, kind: Int, special: Special? = nil) {
            self.id = id
            self.kind = kind
            self.special = special
        }

        /// The kind used for matching; color clearers match nothing.
        var matchKind: Int? { special == .colorClearer ? nil : kind }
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
        /// 1 for the move's own clear, 2+ for cascades after it.
        var cascade = 1
        /// Powerups that went off in this clear (cell index -> powerup), so
        /// the UI can show each blast, including ones set off by a cascade.
        var blasts: [Int: Special] = [:]
    }

    let difficulty: MatchThreeDifficulty
    private(set) var board: [Gem]
    private(set) var score = 0
    private(set) var movesLeft: Int
    private var rng: SeededGenerator
    private var nextID = 0
    /// Optional so saves from before unlimited mode still load.
    private var unlimited: Bool?
    private var playedCount: Int?

    /// An unlimited game has no move limit and no target, so it never
    /// finishes by itself; the player ends it.
    init(difficulty: MatchThreeDifficulty, seed: UInt64, unlimited: Bool = false) {
        self.difficulty = difficulty
        self.unlimited = unlimited
        self.playedCount = 0
        self.movesLeft = difficulty.moves
        self.rng = SeededGenerator(seed: seed)
        self.board = []
        self.board = makeStableBoard()
    }

    /// A game on a hand-made board (for tests).
    init(difficulty: MatchThreeDifficulty, seed: UInt64, board: [Gem]) {
        precondition(board.count == Self.size * Self.size)
        self.difficulty = difficulty
        self.movesLeft = difficulty.moves
        self.rng = SeededGenerator(seed: seed)
        self.board = board
        self.nextID = (board.map(\.id).max() ?? -1) + 1
    }

    var currentPlayer: Int { 0 }
    var isUnlimited: Bool { unlimited ?? false }
    var movesPlayed: Int { playedCount ?? (difficulty.moves - movesLeft) }
    var didWin: Bool { !isUnlimited && score >= difficulty.targetScore }
    var isFinished: Bool { !isUnlimited && (didWin || movesLeft == 0) }

    /// "Keep Playing" after a win: same board and score, no more limits.
    mutating func continueUnlimited() {
        playedCount = movesPlayed
        unlimited = true
    }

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
        var forced = Self.swapActivation(cells, move: move)
        guard !forced.cells.isEmpty || !Self.matches(in: cells).isEmpty else { throw MoveError.noMatch }

        var steps = [Step(kind: .swap, board: cells, score: score)]
        var cascade = 1
        while true {
            let result = Self.resolve(cells, forced: forced.cells, fired: forced.fired, swapped: cascade == 1 ? [move.a, move.b] : [])
            forced = ([], [])
            if result.cleared.isEmpty { break }
            score += result.cleared.count * Self.pointsPerGem * cascade
            for i in result.cleared { cells[i] = nil }
            for (i, special) in result.created {
                let gem = cells[i]!
                cells[i] = Gem(id: gem.id, kind: gem.kind, special: special)
            }
            steps.append(Step(kind: .clear, board: cells, score: score, cascade: cascade, blasts: result.fired))
            dropAndRefill(&cells)
            steps.append(Step(kind: .fall, board: cells, score: score, cascade: cascade))
            cascade += 1
        }
        board = cells.map { $0! }
        playedCount = movesPlayed + 1
        if !isUnlimited { movesLeft -= 1 }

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

    /// A straight line of 3+ gems of one kind.
    struct Run: Equatable {
        let cells: [Int]
        let horizontal: Bool
    }

    static func runs(in cells: [Gem?]) -> [Run] {
        var result: [Run] = []
        for line in 0..<size {
            for horizontal in [true, false] {
                let idx = { (k: Int) in horizontal ? line * size + k : k * size + line }
                var runStart = 0
                for k in 1...size {
                    let start = cells[idx(runStart)]?.matchKind
                    let same = k < size && start != nil && cells[idx(k)]?.matchKind == start
                    if !same {
                        if k - runStart >= 3, start != nil {
                            result.append(Run(cells: (runStart..<k).map(idx), horizontal: horizontal))
                        }
                        runStart = k
                    }
                }
            }
        }
        return result
    }

    /// Cells that are part of a horizontal or vertical run of 3+ of one kind.
    static func matches(in cells: [Gem?]) -> Set<Int> {
        Set(runs(in: cells).flatMap(\.cells))
    }

    // MARK: - Powerups

    /// What a swap sets off by itself, before any matches: a color clearer
    /// clears every gem of the other gem's kind, and two powerups swapped
    /// together both fire. `fired` lists powerups already used up.
    static func swapActivation(_ cells: [Gem?], move: Move) -> (cells: Set<Int>, fired: Set<Int>) {
        guard let a = cells[move.a], let b = cells[move.b] else { return ([], []) }
        let n = size * size
        switch (a.special, b.special) {
        case (.colorClearer, .colorClearer):
            return (Set(0..<n), [move.a, move.b])
        case (.colorClearer, _), (_, .colorClearer):
            let (clearer, other) = a.special == .colorClearer ? (move.a, b) : (move.b, a)
            let sameKind = (0..<n).filter { cells[$0]?.matchKind == other.kind }
            return (Set(sameKind).union([clearer]), [clearer])
        case (.some, .some):
            return ([move.a, move.b], [])
        default:
            return ([], [])
        }
    }

    /// Whether swapping `a` and `b` is legal without making a match.
    static func isPowerupSwap(_ cells: [Gem?], _ a: Int, _ b: Int) -> Bool {
        let (x, y) = (cells[a]?.special, cells[b]?.special)
        return x == .colorClearer || y == .colorClearer || (x != nil && y != nil)
    }

    /// Cells a powerup clears when it fires at `index`.
    static func blast(of special: Special, at index: Int, in cells: [Gem?]) -> Set<Int> {
        let r = index / size, c = index % size
        switch special {
        case .rowClearer:
            return Set((0..<size).map { r * size + $0 })
        case .columnClearer:
            return Set((0..<size).map { $0 * size + c })
        case .bomb:
            var area = Set<Int>()
            for dr in -1...1 { for dc in -1...1 where (0..<size).contains(r + dr) && (0..<size).contains(c + dc) {
                area.insert((r + dr) * size + c + dc)
            } }
            return area
        case .colorClearer:
            // Set off by another blast: takes out the most common kind.
            var counts = [Int](repeating: 0, count: kinds)
            for g in cells { if let k = g?.matchKind { counts[k] += 1 } }
            let kind = counts.indices.max { counts[$0] < counts[$1] || (counts[$0] == counts[$1] && $0 > $1) }!
            return Set(cells.indices.filter { cells[$0]?.matchKind == kind }).union([index])
        }
    }

    /// One clear step: matches plus `forced` cells, every powerup caught in
    /// them fires (and can set off more), and big matches leave a powerup
    /// behind. `swapped` cells are preferred spots for new powerups.
    static func resolve(_ cells: [Gem?], forced: Set<Int>, fired alreadyFired: Set<Int>, swapped: [Int])
        -> (cleared: Set<Int>, created: [Int: Special], fired: [Int: Special])
    {
        let found = runs(in: cells)
        let created = powerupsCreated(by: found, in: cells, swapped: swapped)
        var cleared = forced.union(found.flatMap(\.cells))
        var fired = alreadyFired
        var blasts: [Int: Special] = [:]
        var pending = Array(cleared)
        while let i = pending.popLast() {
            guard let special = cells[i]?.special, !fired.contains(i) else { continue }
            fired.insert(i)
            blasts[i] = special
            for hit in blast(of: special, at: i, in: cells) where !cleared.contains(hit) && cells[hit] != nil {
                cleared.insert(hit)
                pending.append(hit)
            }
        }
        cleared.subtract(created.keys)
        // A color clearer used up by the swap itself still shows its blast.
        for i in alreadyFired where cells[i]?.special == .colorClearer { blasts[i] = .colorClearer }
        return (cleared, created, blasts)
    }

    /// Where new powerups appear: 5 in a line makes a color clearer, runs that
    /// cross (L or T) make a bomb, and 4 in a line makes a row/column clearer.
    static func powerupsCreated(by runs: [Run], in cells: [Gem?], swapped: [Int]) -> [Int: Special] {
        var created: [Int: Special] = [:]
        var used = Set<Int>() // indices into `runs`

        func place(_ special: Special, in candidates: [Int], preferring: [Int]) {
            // A powerup already sitting in the run fires instead of hosting the new one.
            let free = candidates.filter { cells[$0]?.special == nil && created[$0] == nil }
            guard !free.isEmpty else { return }
            let spot = preferring.first(where: free.contains) ?? free[free.count / 2]
            created[spot] = special
        }

        for (i, run) in runs.enumerated() where run.cells.count >= 5 {
            used.insert(i)
            place(.colorClearer, in: run.cells, preferring: swapped)
        }
        for (i, h) in runs.enumerated() where h.horizontal && !used.contains(i) {
            for (j, v) in runs.enumerated() where !v.horizontal && !used.contains(j) {
                guard let shared = h.cells.first(where: v.cells.contains) else { continue }
                used.formUnion([i, j])
                place(.bomb, in: [shared] + h.cells + v.cells, preferring: [shared])
                break
            }
        }
        for (i, run) in runs.enumerated() where run.cells.count == 4 && !used.contains(i) {
            place(run.horizontal ? .rowClearer : .columnClearer, in: run.cells, preferring: swapped)
        }
        return created
    }

    static func validSwaps(in cells: [Gem?]) -> [Move] {
        var moves: [Move] = []
        var work = cells
        for i in 0..<(size * size) {
            for j in [i + 1, i + size] where j < size * size && areAdjacent(i, j) {
                work.swapAt(i, j)
                if isPowerupSwap(work, i, j) || !matches(in: work).isEmpty { moves.append(Move(i, j)) }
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

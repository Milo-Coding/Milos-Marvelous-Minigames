import Foundation

/// Single-player swap-to-match puzzle on an 8x8 board. Cells are indexed
/// row-major (0 is top-left). Swapping two adjacent gems must line up 3+ of a
/// kind; matches clear, gems fall, new gems drop in, and cascades score more.
/// A level has Goals to meet in a number of moves; Unlimited has neither.
struct MatchThreeEngine: LevelEngine, Equatable {
    static let size = 8
    static let pointsPerGem = 10
    /// The level number that stands for Unlimited.
    static let unlimitedLevel = 0

    /// Something a level asks for.
    enum Goal: Codable, Hashable, Sendable {
        case score(Int)
        /// Clear this many gems of a kind.
        case collect(kind: Int, count: Int)
        /// Break all the ice.
        case ice
    }

    struct Config: Equatable, Sendable {
        /// Different gems on the board.
        let kinds: Int
        let goals: [Goal]
        let moves: Int
        /// Cells under ice, and how many of them are under two layers.
        var ice = 0
        var doubleIce = 0
        /// Rows and columns at the rim that stay free of ice.
        var iceMargin = 0

        /// Levels take turns: score, collect, ice. A Challenge asks for two
        /// things at once.
        static func of(_ level: Int, rng: inout SeededGenerator) -> Config {
            let d = LevelCurve.difficulty(level)
            let kinds = level < 9 ? 5 : 6
            func collect(_ n: Int, each: Int) -> [Goal] {
                Array(0..<kinds).shuffled(using: &rng).prefix(n).sorted().map { .collect(kind: $0, count: each) }
            }
            let moves = LevelCurve.ramp(level, from: 20, to: 26)
            if LevelCurve.isChallenge(level) {
                return Config(kinds: kinds, goals: collect(1, each: LevelCurve.ramp(level, from: 10, to: 22)) + [.ice], moves: moves + 4,
                              ice: LevelCurve.ramp(level, from: 6, to: 16), doubleIce: LevelCurve.ramp(level, from: 0, to: 6), iceMargin: level < 20 ? 1 : 0)
            }
            switch level % 5 {
            case 1, 4:
                let score = (1000 + 1300 * d) * (kinds == 5 ? 1.25 : 1)
                return Config(kinds: kinds, goals: [.score(Int(score / 50) * 50)], moves: moves)
            case 2:
                let n = level < 12 ? 2 : level < 32 ? 3 : 4
                return Config(kinds: kinds, goals: collect(n, each: LevelCurve.ramp(level, from: 14, to: 22)), moves: moves)
            default:
                return Config(kinds: kinds, goals: [.ice], moves: moves + 4, ice: LevelCurve.ramp(level, from: 6, to: 20), doubleIce: LevelCurve.ramp(level, from: 0, to: 8), iceMargin: level < 20 ? 1 : 0)
            }
        }
    }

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
        /// Layers of ice on each cell, and gems cleared of each kind.
        let ice: [Int]
        let collected: [Int]
    }

    let level: Int
    /// Different gems on the board.
    let kinds: Int
    let goals: [Goal]
    let moves: Int
    private(set) var board: [Gem]
    /// Layers of ice under each gem. Clearing the gem breaks one.
    private(set) var ice: [Int]
    let iceAtStart: Int
    /// Gems cleared so far, by kind.
    private(set) var collected: [Int]
    private(set) var score = 0
    private(set) var movesPlayed = 0
    private var rng: SeededGenerator
    private var nextID = 0

    init(level: Int) {
        self.init(level: level, seed: level == Self.unlimitedLevel ? .random(in: .min ... .max) : LevelCurve.seed(level, gameID: "matchThree"))
    }

    init(level: Int, seed: UInt64) {
        var rng = SeededGenerator(seed: seed)
        let c = level == Self.unlimitedLevel ? Config(kinds: 6, goals: [], moves: 0) : Config.of(level, rng: &rng)
        self.init(level: level, config: c, board: [], rng: rng)
        ice = Self.layIce(c, rng: &self.rng)
        board = makeStableBoard()
    }

    /// A game on a hand-made board (for tests).
    init(level: Int = 1, config: Config, board: [Gem], ice: [Int]? = nil, rng: SeededGenerator = SeededGenerator(seed: 1)) {
        self.level = level
        kinds = config.kinds
        goals = config.goals
        moves = config.moves
        self.board = board
        self.ice = ice ?? Array(repeating: 0, count: Self.size * Self.size)
        iceAtStart = ice?.reduce(0, +) ?? (config.ice + config.doubleIce)
        collected = Array(repeating: 0, count: config.kinds)
        self.rng = rng
        nextID = (board.map(\.id).max() ?? -1) + 1
    }

    /// Ice lies in the same patch on the left and the right half, and never in
    /// a corner, which few matches reach.
    private static func layIce(_ c: Config, rng: inout SeededGenerator) -> [Int] {
        var ice = Array(repeating: 0, count: size * size)
        let m = c.iceMargin
        let corners = [0, (size - 1) * size]
        let half = (0..<size * size).filter { i in
            let r = i / size, c = i % size
            return r >= m && r < size - m && c >= m && c < size / 2 && !corners.contains(i)
        }.shuffled(using: &rng)
        // Cells near a few random centers, so the ice forms patches.
        let centers = half.prefix(2)
        func distance(_ a: Int, _ b: Int) -> Int { abs(a / size - b / size) + abs(a % size - b % size) }
        func nearness(_ i: Int) -> Int { centers.map { distance($0, i) }.min()! }
        let order = half.sorted { nearness($0) < nearness($1) }
        func mirror(_ i: Int) -> Int { i / size * size + size - 1 - i % size }
        let cells = order.flatMap { [$0, mirror($0)] }
        for i in cells.prefix(c.ice) { ice[i] = 1 }
        for i in cells.prefix(c.doubleIce) { ice[i] = 2 }
        return ice
    }

    var isUnlimited: Bool { level == Self.unlimitedLevel }
    var movesLeft: Int { max(0, moves - movesPlayed) }
    var iceLeft: Int { ice.reduce(0, +) }
    var hasStarted: Bool { movesPlayed > 0 }

    /// What's still missing for a Goal; 0 once it's met.
    static func missing(_ goal: Goal, score: Int, collected: [Int], ice: [Int]) -> Int {
        switch goal {
        case let .score(n): max(0, n - score)
        case let .collect(kind, count): max(0, count - collected[kind])
        case .ice: ice.reduce(0, +)
        }
    }
    func missing(_ goal: Goal) -> Int { Self.missing(goal, score: score, collected: collected, ice: ice) }

    var isWon: Bool { !isUnlimited && goals.allSatisfy { missing($0) == 0 } }
    var isLost: Bool { !isUnlimited && !isWon && movesLeft == 0 }

    /// Moves that must be left for 3 and 2 stars.
    var starLimits: (three: Int, two: Int) { (max(2, moves * 3 / 10), max(1, moves / 8)) }
    /// What finishing with these moves left earns.
    var stars: Int { movesLeft >= starLimits.three ? 3 : movesLeft >= starLimits.two ? 2 : 1 }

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

        var steps = [step(.swap, cells)]
        var cascade = 1
        while true {
            let result = Self.resolve(cells, forced: forced.cells, fired: forced.fired, swapped: cascade == 1 ? [move.a, move.b] : [])
            forced = ([], [])
            if result.cleared.isEmpty { break }
            score += result.cleared.count * Self.pointsPerGem * cascade
            for i in result.cleared {
                if let kind = cells[i]?.matchKind { collected[kind] += 1 }
                cells[i] = nil
            }
            // A gem that turned into a Powerup was part of a match too.
            for i in result.created.keys { collected[cells[i]!.kind] += 1 }
            for i in result.cleared.union(result.created.keys) where ice[i] > 0 { ice[i] -= 1 }
            for (i, special) in result.created {
                let gem = cells[i]!
                cells[i] = Gem(id: gem.id, kind: gem.kind, special: special)
            }
            steps.append(step(.clear, cells, cascade: cascade, blasts: result.fired))
            dropAndRefill(&cells)
            steps.append(step(.fall, cells, cascade: cascade))
            cascade += 1
        }
        board = cells.map { $0! }
        movesPlayed += 1

        if !isFinished && legalMoves().isEmpty {
            reshuffle()
            steps.append(step(.shuffle, board))
        }
        return steps
    }

    private func step(_ kind: Step.Kind, _ cells: [Gem?], cascade: Int = 1, blasts: [Int: Special] = [:]) -> Step {
        Step(kind: kind, board: cells, score: score, cascade: cascade, blasts: blasts, ice: ice, collected: collected)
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
            let counts = Dictionary(cells.compactMap { $0?.matchKind }.map { ($0, 1) }, uniquingKeysWith: +)
            let kind = counts.max { ($0.value, $1.key) < ($1.value, $0.key) }?.key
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
        return Gem(id: nextID, kind: kind ?? Int.random(in: 0..<kinds, using: &rng))
    }

    /// A full board with no ready-made matches and at least one valid swap.
    private mutating func makeStableBoard() -> [Gem] {
        while true {
            var dealt = [Int](repeating: -1, count: Self.size * Self.size)
            for i in dealt.indices {
                let r = i / Self.size, c = i % Self.size
                var allowed = Array(0..<kinds)
                if c >= 2, dealt[i - 1] == dealt[i - 2] { allowed.removeAll { $0 == dealt[i - 1] } }
                if r >= 2, dealt[i - Self.size] == dealt[i - 2 * Self.size] { allowed.removeAll { $0 == dealt[i - Self.size] } }
                dealt[i] = allowed.randomElement(using: &rng)!
            }
            let cells: [Gem?] = dealt.map { Gem(id: 0, kind: $0) }
            if !Self.validSwaps(in: cells).isEmpty {
                return dealt.map { newGem(kind: $0) }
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

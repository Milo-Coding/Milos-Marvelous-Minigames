import Foundation

/// Grill Sort: food sits on Grills of 3 Spots. Move one item at a time to an
/// empty Spot on another Grill; three of the same item on one Grill clears
/// them. A Grill left empty is refilled from its Plate Stack. A Locked Grill
/// opens once a given item has been cleared. Clear everything before the
/// timer runs out.
struct GrillSortEngine: LevelEngine, Equatable {
    static let spotsPerGrill = 3

    struct Config: Equatable, Sendable {
        let grills: Int
        let kinds: Int
        /// Plates under each Grill.
        let plateDepth: Int
        let lockedGrills: Int
        /// Empty Spots on the board at the start.
        let freeSpots: Int
        /// Seconds allowed per move of a good solution.
        let pace: Double

        static func of(_ level: Int) -> Config {
            let challenge = LevelCurve.isChallenge(level)
            return Config(grills: LevelCurve.ramp(level, from: 4, to: 12),
                          kinds: LevelCurve.ramp(level, from: 4, to: 16),
                          plateDepth: level < 3 ? 0 : LevelCurve.ramp(level, from: 1, to: 3),
                          lockedGrills: level < 7 ? 0 : LevelCurve.ramp(level, from: 1, to: 3),
                          freeSpots: 6,
                          pace: 6 - 3.2 * LevelCurve.difficulty(level) - (challenge ? 0.2 : 0))
        }
    }

    struct Grill: Codable, Equatable, Sendable {
        /// Food kinds on the Grill (nil = empty Spot).
        var spots: [Int?]
        /// Plates waiting underneath, the next one first.
        var plates: [[Int]]
        /// Locked until this kind has been cleared once.
        var lockKey: Int?

        var isLocked: Bool { lockKey != nil }
        var isEmpty: Bool { spots.allSatisfy { $0 == nil } }
        var hasRoom: Bool { spots.contains(nil) }
    }

    struct Spot: Codable, Hashable, Sendable {
        let grill: Int
        let index: Int
    }

    enum MoveError: Error, Equatable { case finished, illegal }

    private struct Snapshot: Codable, Equatable, Sendable {
        var grills: [Grill]
        var cleared: Int
    }

    let level: Int
    private(set) var grills: [Grill]
    /// Sets of three cleared so far.
    private(set) var cleared = 0
    let totalTriples: Int
    /// The time the level starts with.
    let seconds: Double
    private(set) var timeLeft: Double
    private(set) var shufflesLeft = 1
    private(set) var moveCount = 0
    private var rng: SeededGenerator
    private var history: [Snapshot] = []
    /// The last Grill that cleared a set, for the UI to celebrate.
    private(set) var lastClear: Int?
    private(set) var lastClearKind: Int?
    /// The board it was dealt.
    private let start: [Grill]

    /// A Challenge covers the plates: the next one can't be seen.
    var coversPlates: Bool { LevelCurve.isChallenge(level) }

    // MARK: - Setup

    init(level: Int) {
        var rng = SeededGenerator(seed: LevelCurve.seed(level, gameID: "grillSort"))
        let config = Config.of(level)
        while true {
            let grills = Self.deal(config, rng: &rng)
            if let moves = Self.solutionLength(grills, attempts: 12, rng: &rng) {
                // To the next 5 seconds.
                let seconds = ((Double(moves) * config.pace + 10) / 5).rounded(.up) * 5
                self.init(grills: grills, seconds: seconds, level: level, rng: rng)
                return
            }
        }
    }

    /// A game on hand-made Grills (for tests and the solver).
    init(grills: [Grill], seconds: Double = 300, level: Int = 1, rng: SeededGenerator = SeededGenerator(seed: 1)) {
        self.level = level
        self.grills = grills
        start = grills
        let items = grills.reduce(0) { $0 + $1.spots.count { $0 != nil } + $1.plates.reduce(0) { $0 + $1.count } }
        totalTriples = items / 3
        self.seconds = seconds
        timeLeft = seconds
        self.rng = rng
    }

    /// The same board, with full time and a fresh Booster.
    func restarted() -> Self { Self(grills: start, seconds: seconds, level: level, rng: rng) }

    /// Deals shuffled triples onto Grills and Plates, leaving `freeSpots`
    /// empty on top, with no ready-made triple anywhere.
    private static func deal(_ c: Config, rng: inout SeededGenerator) -> [Grill] {
        let capacity = c.grills * spotsPerGrill * (1 + c.plateDepth)
        let triples = (capacity - c.freeSpots) / 3
        var items = (0..<triples).flatMap { t in [Int](repeating: t % c.kinds, count: 3) }
        while true {
            items.shuffle(using: &rng)
            // Which top Spots stay empty (never on locked Grills).
            let lockedIDs = Set((0..<c.grills).shuffled(using: &rng).prefix(c.lockedGrills))
            let openSpots = (0..<c.grills).filter { !lockedIDs.contains($0) }.flatMap { g in (0..<spotsPerGrill).map { g * spotsPerGrill + $0 } }
            let empty = Set(openSpots.shuffled(using: &rng).prefix(c.freeSpots))
            var next = items.makeIterator()
            var grills: [Grill] = (0..<c.grills).map { g in
                let spots: [Int?] = (0..<spotsPerGrill).map { empty.contains(g * spotsPerGrill + $0) ? nil : next.next()! }
                let plates = (0..<c.plateDepth).map { _ in (0..<spotsPerGrill).map { _ in next.next()! } }
                return Grill(spots: spots, plates: plates, lockKey: nil)
            }
            let layers = grills.flatMap { [$0.spots.compactMap { $0 }] + $0.plates }
            guard !layers.contains(where: { $0.count == 3 && Set($0).count == 1 }) else { continue }
            // Each lock opens on a kind that also appears outside locked Grills.
            for g in lockedIDs.sorted() {
                let outside = grills.indices.filter { !lockedIDs.contains($0) }.flatMap { grills[$0].spots.compactMap { $0 } }
                grills[g].lockKey = outside.randomElement(using: &rng)
            }
            return grills
        }
    }

    // MARK: - State

    var isWon: Bool { cleared == totalTriples }
    var isLost: Bool { !isWon && timeLeft <= 0 }
    var hasStarted: Bool { moveCount > 0 }
    var canUndo: Bool { !history.isEmpty && !isFinished }
    var canShuffle: Bool { shufflesLeft > 0 && !isFinished }

    /// The share of the time that must be left for 3 and 2 stars.
    static let starShares = (three: 0.35, two: 0.15)
    var stars: Int {
        let share = timeLeft / seconds
        return share >= Self.starShares.three ? 3 : share >= Self.starShares.two ? 2 : 1
    }

    func item(at s: Spot) -> Int? { grills[s.grill].spots[s.index] }

    var hasMove: Bool {
        let open = grills.indices.filter { !grills[$0].isLocked }
        let withRoom = open.filter { grills[$0].hasRoom }
        return open.contains { g in
            !grills[g].isEmpty && withRoom.contains { $0 != g }
        }
    }

    /// Whether an item can go from `from` to Grill `to`.
    func canMove(from: Spot, toGrill to: Int) -> Bool {
        guard !isFinished, from.grill != to, grills.indices.contains(to) else { return false }
        guard item(at: from) != nil, !grills[from.grill].isLocked, !grills[to].isLocked else { return false }
        return grills[to].hasRoom
    }

    // MARK: - Moves

    /// Moves the item on `from` to Grill `to`: into `index` if given and
    /// free, otherwise its first empty Spot.
    mutating func move(from: Spot, toGrill to: Int, index: Int? = nil) throws {
        guard canMove(from: from, toGrill: to) else { throw isFinished ? MoveError.finished : MoveError.illegal }
        let target = index.flatMap { grills[to].spots[$0] == nil ? $0 : nil } ?? grills[to].spots.firstIndex(of: nil)!
        history.append(Snapshot(grills: grills, cleared: cleared))
        if history.count > 30 { history.removeFirst() }
        let kind = grills[from.grill].spots[from.index]!
        grills[from.grill].spots[from.index] = nil
        grills[to].spots[target] = kind
        moveCount += 1
        lastClear = nil
        settle([to, from.grill])
    }

    /// Clears finished triples and refills empty Grills, until nothing changes.
    private mutating func settle(_ touched: [Int]) {
        var queue = touched
        while let g = queue.popLast() {
            let spots = grills[g].spots
            if let k = spots[0], spots.allSatisfy({ $0 == k }) {
                grills[g].spots = Array(repeating: nil, count: Self.spotsPerGrill)
                cleared += 1
                lastClear = g
                lastClearKind = k
                for i in grills.indices where grills[i].lockKey == k {
                    grills[i].lockKey = nil
                    queue.append(i)
                }
            }
            if grills[g].isEmpty, !grills[g].plates.isEmpty {
                grills[g].spots = grills[g].plates.removeFirst().map(Optional.some)
                queue.append(g)
            }
        }
    }

    /// Takes back the last move. Free, but the time it took is gone.
    mutating func undo() {
        guard canUndo, let s = history.popLast() else { return }
        grills = s.grills
        cleared = s.cleared
        lastClear = nil
    }

    /// Mixes up the items on every open Grill, keeping which Spots are filled.
    mutating func shuffle() {
        guard canShuffle else { return }
        let spots = grills.indices.filter { !grills[$0].isLocked }.flatMap { g in
            (0..<Self.spotsPerGrill).compactMap { grills[g].spots[$0] == nil ? nil : Spot(grill: g, index: $0) }
        }
        var items = spots.map { item(at: $0)! }
        items.shuffle(using: &rng)
        for (s, k) in zip(spots, items) { grills[s.grill].spots[s.index] = k }
        shufflesLeft -= 1
        history = []
        lastClear = nil
        settle(Set(spots.map(\.grill)).sorted())
    }

    mutating func tick(_ seconds: Double) {
        guard !isFinished else { return }
        timeLeft = max(0, timeLeft - seconds)
    }

    // MARK: - Solvability

    /// All moves as (from, to-grill).
    func moves() -> [(Spot, Int)] {
        var result: [(Spot, Int)] = []
        for g in grills.indices where !grills[g].isLocked {
            for i in 0..<Self.spotsPerGrill where grills[g].spots[i] != nil {
                for t in grills.indices where canMove(from: Spot(grill: g, index: i), toGrill: t) {
                    result.append((Spot(grill: g, index: i), t))
                }
            }
        }
        return result
    }

    /// Plays greedily (finish sets, build pairs, empty Grills) with random
    /// tie-breaks, and returns the moves of the shortest attempt that clears
    /// the deal, or nil if none does.
    static func solutionLength(_ grills: [Grill], attempts: Int, rng: inout SeededGenerator) -> Int? {
        var best: Int?
        for _ in 0..<attempts {
            var e = GrillSortEngine(grills: grills, seconds: .infinity)
            while !e.isWon, e.moveCount < min(600, best ?? 600) {
                guard let m = e.greedyMove(rng: &rng) else { break }
                try? e.move(from: m.0, toGrill: m.1)
                e.history = []
            }
            if e.isWon { best = min(best ?? .max, e.moveCount) }
        }
        return best
    }

    /// A sensible move for the solver (and a hint, if one is ever wanted).
    func greedyMove(rng: inout SeededGenerator) -> (Spot, Int)? {
        let all = moves()
        guard !all.isEmpty else { return nil }
        func count(_ k: Int, on g: Int) -> Int { grills[g].spots.count { $0 == k } }
        func score(_ m: (Spot, Int)) -> Int {
            let k = item(at: m.0)!
            let src = grills[m.0.grill]
            var s = 0
            let there = count(k, on: m.1)
            if there == 2 { s += 100 }                       // completes a set
            if there == 1 { s += 20 }                        // builds a pair
            if count(k, on: m.0.grill) >= 2 { s -= 30 }      // breaks a pair
            if src.spots.count(where: { $0 != nil }) == 1 { s += src.plates.isEmpty ? 5 : 15 } // empties a Grill
            // Don't fill a Grill with mismatched food.
            let others = grills[m.1].spots.compactMap { $0 }.filter { $0 != k }
            if !others.isEmpty { s -= 10 }
            return s
        }
        let scored = all.map { ($0, score($0)) }
        let best = scored.map(\.1).max()!
        // Mostly the best move, sometimes a near one, so retries explore.
        let pool = scored.filter { $0.1 >= best - (Int.random(in: 0..<4, using: &rng) == 0 ? 15 : 0) }
        return pool.randomElement(using: &rng)!.0
    }
}

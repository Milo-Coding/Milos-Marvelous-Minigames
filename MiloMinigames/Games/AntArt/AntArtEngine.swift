import Foundation

/// Ant Art: colored Cubes sit in Stacks. Tapping a Stack sends the
/// same-color Cubes on its top, one Ant each, into the Picture, which fills
/// one row at a time from the bottom: only the Current Row takes Cubes.
/// Cubes it can't take yet go to the Waiting Area (5 spots) and move in by
/// themselves once their color is needed. The game is lost when the Waiting
/// Area is full and no Stack has a usable Cube on top.
struct AntArtEngine: Codable, Equatable, Sendable {
    static let waitingSpots = 5

    struct Config: Equatable, Sendable {
        let size: Int
        let colors: Int
        let stacks: Int
        /// How far cubes may drift from the order they're needed in.
        let scramble: Int

        static func of(_ d: PuzzleDifficulty) -> Config {
            switch d {
            case .easy: Config(size: 12, colors: 4, stacks: 6, scramble: 6)
            case .medium: Config(size: 16, colors: 5, stacks: 7, scramble: 10)
            case .hard: Config(size: 20, colors: 6, stacks: 8, scramble: 14)
            }
        }
    }

    /// An sRGB color, 0...1.
    struct RGB: Codable, Equatable, Hashable, Sendable {
        var r: Double, g: Double, b: Double
    }

    /// Where a tapped Cube went.
    enum Landing: Equatable, Sendable {
        case picture(Int)
        case waiting(Int)
    }

    /// One Ant trip: a Cube of `color` from Stack `from` to `to`.
    struct Trip: Equatable, Sendable {
        let from: Int
        let color: Int
        let to: Landing
    }

    let difficulty: PuzzleDifficulty
    /// The emoji the Picture was made from.
    let subject: String
    let size: Int
    let palette: [RGB]
    /// The color each pixel needs (nil = background, no Cube needed).
    let target: [Int?]
    private(set) var filled: [Bool]
    /// Each Stack's Cubes, bottom first.
    private(set) var stacks: [[Int]]
    private(set) var waiting: [Int?] = Array(repeating: nil, count: waitingSpots)
    private(set) var taps = 0

    // MARK: - Setup

    /// A game on a given Picture. Cubes are dealt so the Picture can always
    /// be finished, then scrambled a little and re-checked.
    init(difficulty: PuzzleDifficulty, subject: String, size: Int, palette: [RGB], target: [Int?], stackCount: Int, scramble: Int, seed: UInt64) {
        self.difficulty = difficulty
        self.subject = subject
        self.size = size
        self.palette = palette
        self.target = target
        filled = target.map { $0 == nil }
        var rng = SeededGenerator(seed: seed)
        stacks = []
        var amount = scramble
        while true {
            let dealt = Self.deal(target: target, size: size, stackCount: stackCount, scramble: amount, rng: &rng)
            var trial = self
            trial.stacks = dealt
            if trial.solvedGreedily() {
                stacks = dealt
                return
            }
            amount = max(0, amount - 1)
        }
    }

    /// A game from hand-made Stacks (for tests).
    init(size: Int, target: [Int?], stacks: [[Int]], palette: [RGB] = []) {
        difficulty = .easy
        subject = "?"
        self.size = size
        self.palette = palette
        self.target = target
        filled = target.map { $0 == nil }
        self.stacks = stacks
    }

    /// Cubes in the order the Picture needs them (bottom row first), nudged
    /// out of order by up to `scramble` places, then pushed onto random
    /// Stacks last-needed first, so every Stack's top is needed soonest.
    private static func deal(target: [Int?], size: Int, stackCount: Int, scramble: Int, rng: inout SeededGenerator) -> [[Int]] {
        var order: [Int] = []
        for row in (0..<size).reversed() {
            var colors = (0..<size).compactMap { target[row * size + $0] }
            colors.shuffle(using: &rng)
            order += colors
        }
        if scramble > 0 {
            for i in order.indices {
                let j = min(order.count - 1, i + Int.random(in: 0...scramble, using: &rng))
                order.swapAt(i, j)
            }
        }
        var stacks = [[Int]](repeating: [], count: stackCount)
        for color in order.reversed() {
            stacks[Int.random(in: 0..<stackCount, using: &rng)].append(color)
        }
        return stacks
    }

    // MARK: - State

    /// The lowest row with an unfilled pixel.
    var currentRow: Int? {
        (0..<size).reversed().first { row in (0..<size).contains { !filled[row * size + $0] } }
    }

    var isWon: Bool { !filled.contains(false) }
    var isLost: Bool { !isWon && !stacks.indices.contains(where: canTap) }
    var isFinished: Bool { isWon || isLost }
    var hasStarted: Bool { taps > 0 }
    var cubesLeft: Int { filled.count { !$0 } }

    /// The first unfilled pixel of `color` in the Current Row.
    func slot(for color: Int) -> Int? {
        guard let row = currentRow else { return nil }
        return (0..<size).map { row * size + $0 }.first { !filled[$0] && target[$0] == color }
    }

    /// The color and count of the same-color run on top of a Stack.
    func topRun(_ stack: Int) -> (color: Int, count: Int)? {
        guard let top = stacks[stack].last else { return nil }
        let run = stacks[stack].reversed().prefix { $0 == top }.count
        return (top, run)
    }

    /// A Stack can be tapped if its top Cube has somewhere to go.
    func canTap(_ stack: Int) -> Bool {
        guard let top = stacks[stack].last else { return false }
        return slot(for: top) != nil || waiting.contains(nil)
    }

    // MARK: - Moves

    /// Sends the top run of `stack`, Cube by Cube, while each one has
    /// somewhere to go. Returns the Ant trips, then lets waiting Cubes in.
    @discardableResult
    mutating func tap(_ stack: Int) -> [Trip] {
        guard !isFinished, stacks.indices.contains(stack), canTap(stack), let run = topRun(stack) else { return [] }
        var trips: [Trip] = []
        for _ in 0..<run.count {
            if let p = slot(for: run.color) {
                filled[p] = true
                trips.append(Trip(from: stack, color: run.color, to: .picture(p)))
            } else if let w = waiting.firstIndex(of: nil) {
                waiting[w] = run.color
                trips.append(Trip(from: stack, color: run.color, to: .waiting(w)))
            } else {
                break
            }
            stacks[stack].removeLast()
            drainWaiting()
        }
        taps += 1
        return trips
    }

    /// Waiting Cubes move into the Picture whenever the Current Row needs them.
    private mutating func drainWaiting() {
        var moved = true
        while moved {
            moved = false
            for w in waiting.indices {
                guard let c = waiting[w], let p = slot(for: c) else { continue }
                filled[p] = true
                waiting[w] = nil
                moved = true
            }
        }
    }

    // MARK: - Solver

    /// Plays greedily: prefer runs that fit the Current Row entirely, then
    /// those that waste the fewest Waiting spots. Used to check deals.
    func solvedGreedily() -> Bool {
        var e = self
        while !e.isFinished {
            guard let s = e.greedyTap() else { return false }
            e.tap(s)
        }
        return e.isWon
    }

    func greedyTap() -> Int? {
        let options = stacks.indices.filter(canTap)
        guard !options.isEmpty, let row = currentRow else { return nil }
        let free = waiting.count { $0 == nil }
        // How many Cubes of each color the Current Row still needs.
        var need: [Int: Int] = [:]
        for i in (0..<size).map({ row * size + $0 }) where !filled[i] { need[target[i]!, default: 0] += 1 }
        // Prefer runs that fit the row entirely; then those parking the fewest.
        func parked(_ s: Int) -> Int {
            let run = topRun(s)!
            return min(max(0, run.count - need[run.color, default: 0]), free)
        }
        return options.min { (parked($0), -topRun($0)!.count) < (parked($1), -topRun($1)!.count) }
    }
}

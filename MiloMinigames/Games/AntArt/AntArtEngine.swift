import Foundation

/// Ant Art: the Picture starts complete. Stacks wait in Lanes, each one color
/// with a counter. Tapping the front Stack of a Lane moves it into a free spot
/// in the Waiting Area, and from there its Ants carry off exposed pixels of
/// its color, one per Ant, until its counter reaches zero and the spot frees
/// up. Clear the whole Picture. If the Waiting Area is full and none of its
/// Stacks can reach a pixel of its color, the game is lost.
///
/// Time is the UI's business: each `step()` lets every Stack in the Waiting
/// Area send one Ant.
struct AntArtEngine: Codable, Equatable, Sendable {
    static let waitingSpots = 5
    static let laneCount = 4

    struct Config: Equatable, Sendable {
        let size: Int
        let colors: Int
        /// How far Stacks may be dealt out of the order the Picture peels in,
        /// in pixel layers.
        let scramble: Double

        static func of(_ d: PuzzleDifficulty) -> Config {
            switch d {
            case .easy: Config(size: 24, colors: 5, scramble: 1)
            case .medium: Config(size: 32, colors: 7, scramble: 2.5)
            case .hard: Config(size: 40, colors: 9, scramble: 4)
            }
        }
    }

    struct RGB: Codable, Equatable, Hashable, Sendable {
        let r, g, b: Double
    }

    /// One color and how many of its pixels are still to be carried off.
    struct Stack: Codable, Equatable, Hashable, Sendable {
        let color: Int
        var count: Int
    }

    /// An Ant leaving a Waiting Area spot to carry off a pixel.
    struct Take: Equatable, Sendable {
        let spot: Int
        let pixel: Int
        let color: Int
    }

    let difficulty: PuzzleDifficulty
    /// The emoji the Picture was made from.
    let subject: String
    let size: Int
    let palette: [RGB]
    /// Each pixel's color (nil = background, nothing to carry off).
    let target: [Int?]
    /// Pixels already carried off.
    private(set) var removed: [Bool]
    /// Stacks waiting to be tapped, front first.
    private(set) var lanes: [[Stack]]
    /// The Waiting Area: Stacks whose Ants are at work.
    private(set) var waiting: [Stack?] = Array(repeating: nil, count: waitingSpots)
    private(set) var taps = 0

    // MARK: - Setup

    init(difficulty: PuzzleDifficulty, subject: String, size: Int, palette: [RGB], target: [Int?], scramble: Double, seed: UInt64) {
        self.difficulty = difficulty
        self.subject = subject
        self.size = size
        self.palette = palette
        self.target = target
        removed = target.map { $0 == nil }
        var rng = SeededGenerator(seed: seed)
        var noise = scramble
        var tries = 0
        while true {
            lanes = Self.deal(target: target, size: size, scramble: noise, rng: &rng)
            if solvedGreedily() { return }
            tries += 1
            // A board that keeps failing gets dealt closer to peel order.
            if tries % 4 == 0 { noise /= 2 }
        }
    }

    /// A game on hand-made Lanes (for tests).
    init(size: Int, target: [Int?], lanes: [[Stack]], palette: [RGB] = []) {
        difficulty = .easy
        subject = "🧪"
        self.size = size
        self.target = target
        self.palette = palette
        removed = target.map { $0 == nil }
        self.lanes = lanes
    }

    /// Splits each color into Stacks of 8–30 pixels, orders them by how deep
    /// in the Picture their pixels sit (plus some noise), and deals them into
    /// the Lanes in turn.
    private static func deal(target: [Int?], size: Int, scramble: Double, rng: inout SeededGenerator) -> [[Stack]] {
        let depth = peelDepth(target: target, size: size)
        var stacks: [(Stack, Double)] = []
        let colors = Set(target.compactMap { $0 }).sorted()
        for c in colors {
            let pixels = target.indices.filter { target[$0] == c }.sorted { depth[$0] < depth[$1] }
            var i = 0
            while i < pixels.count {
                let left = pixels.count - i
                var n = left <= 30 ? left : Int.random(in: 8...30, using: &rng)
                if (1..<8).contains(left - n) { n = left - 8 } // don't leave a tiny last Stack
                let chunk = pixels[i..<(i + n)]
                let key = chunk.map { Double(depth[$0]) }.reduce(0, +) / Double(n)
                stacks.append((Stack(color: c, count: n), key + Double.random(in: 0...max(scramble, 0.001), using: &rng)))
                i += n
            }
        }
        let ordered = stacks.sorted { $0.1 < $1.1 }.map(\.0)
        var lanes = [[Stack]](repeating: [], count: laneCount)
        for (i, s) in ordered.enumerated() { lanes[i % laneCount].append(s) }
        return lanes
    }

    /// How many layers in each pixel sits: 0 for pixels touching the outside.
    static func peelDepth(target: [Int?], size: Int) -> [Int] {
        var depth = [Int](repeating: Int.max, count: target.count)
        var queue: [Int] = []
        for i in target.indices where target[i] != nil {
            if neighbors(i, size: size).count < 4 || neighbors(i, size: size).contains(where: { target[$0] == nil }) {
                depth[i] = 0
                queue.append(i)
            }
        }
        var head = 0
        while head < queue.count {
            let i = queue[head]; head += 1
            for n in neighbors(i, size: size) where target[n] != nil && depth[n] == Int.max {
                depth[n] = depth[i] + 1
                queue.append(n)
            }
        }
        return depth.map { $0 == Int.max ? 0 : $0 }
    }

    private static func neighbors(_ i: Int, size: Int) -> [Int] {
        let r = i / size, c = i % size
        var n: [Int] = []
        if r > 0 { n.append(i - size) }
        if r < size - 1 { n.append(i + size) }
        if c > 0 { n.append(i - 1) }
        if c < size - 1 { n.append(i + 1) }
        return n
    }

    // MARK: - State

    var hasStarted: Bool { taps > 0 }
    var pixelsLeft: Int { removed.count { !$0 } }
    var isWon: Bool { pixelsLeft == 0 }
    /// The Waiting Area is full and none of its Stacks can reach its color.
    var isLost: Bool {
        !isWon && waiting.allSatisfy { $0 != nil } && waiting.allSatisfy { !canWork($0!.color) }
    }
    var isFinished: Bool { isWon || isLost }
    var hasFreeSpot: Bool { waiting.contains(nil) }
    /// Some Stack in the Waiting Area has a pixel to fetch.
    var isWorking: Bool { waiting.contains { $0.map { canWork($0.color) } ?? false } }

    /// A pixel still in the Picture that touches the outside: the edge, the
    /// background, or a pixel already carried off.
    func isExposed(_ i: Int) -> Bool {
        guard !removed[i] else { return false }
        let r = i / size, c = i % size
        if r == 0 || c == 0 || r == size - 1 || c == size - 1 { return true }
        return removed[i - 1] || removed[i + 1] || removed[i - size] || removed[i + size]
    }

    func canWork(_ color: Int) -> Bool {
        target.indices.contains { target[$0] == color && isExposed($0) }
    }

    func canTap(_ lane: Int) -> Bool {
        !isFinished && hasFreeSpot && lanes.indices.contains(lane) && !lanes[lane].isEmpty
    }

    // MARK: - Play

    /// Moves a Lane's front Stack into the first free spot; returns the spot.
    @discardableResult
    mutating func tap(_ lane: Int) -> Int? {
        guard canTap(lane), let spot = waiting.firstIndex(of: nil) else { return nil }
        waiting[spot] = lanes[lane].removeFirst()
        taps += 1
        return spot
    }

    /// Where an Ant from `spot` starts, in pixel units below the Picture.
    private func anchor(_ spot: Int) -> (x: Double, y: Double) {
        ((Double(spot) + 0.5) * Double(size) / Double(Self.waitingSpots), Double(size) + 2)
    }

    /// Every Stack in the Waiting Area sends one Ant to the nearest exposed
    /// pixel of its color.
    @discardableResult
    mutating func step() -> [Take] {
        guard !isFinished else { return [] }
        var takes: [Take] = []
        for spot in waiting.indices {
            guard let stack = waiting[spot] else { continue }
            let a = anchor(spot)
            let pick = target.indices
                .filter { target[$0] == stack.color && isExposed($0) }
                .min { p, q in
                    let dp = pow(Double(p % size) + 0.5 - a.x, 2) + pow(Double(p / size) + 0.5 - a.y, 2)
                    let dq = pow(Double(q % size) + 0.5 - a.x, 2) + pow(Double(q / size) + 0.5 - a.y, 2)
                    return dp < dq
                }
            guard let pixel = pick else { continue }
            removed[pixel] = true
            takes.append(Take(spot: spot, pixel: pixel, color: stack.color))
            waiting[spot]!.count -= 1
            if waiting[spot]!.count == 0 { waiting[spot] = nil }
        }
        return takes
    }

    // MARK: - Solvability

    /// Plays it through with `greedyTap`, letting Ants work in between.
    func solvedGreedily() -> Bool {
        var e = self
        var guardSteps = 0
        while !e.isFinished, guardSteps < 100_000 {
            guardSteps += 1
            if let lane = e.greedyTap() {
                e.tap(lane)
            } else if e.isWorking {
                e.step()
            } else if let lane = e.lanes.indices.first(where: { e.canTap($0) }) {
                e.tap(lane) // nothing better to do
            } else {
                break
            }
        }
        return e.isWon
    }

    /// A Lane worth tapping now: one whose front color has an exposed pixel,
    /// preferring the color with the most exposed. Nil means wait.
    func greedyTap() -> Int? {
        guard hasFreeSpot else { return nil }
        let exposedCount = Dictionary(target.indices.compactMap { isExposed($0) ? (target[$0]!, 1) : nil }, uniquingKeysWith: +)
        let working = Set(waiting.compactMap { $0?.color })
        let options = lanes.indices.filter { canTap($0) && exposedCount[lanes[$0][0].color, default: 0] > 0 }
        // Two Stacks of one color would compete for the same pixels.
        let fresh = options.filter { !working.contains(lanes[$0][0].color) }
        return (fresh.isEmpty ? options : fresh).max { exposedCount[lanes[$0][0].color]! < exposedCount[lanes[$1][0].color]! }
    }
}

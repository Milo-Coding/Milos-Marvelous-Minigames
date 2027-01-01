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
    static let laneCount = 4

    struct Config: Equatable, Sendable {
        /// Pixels along each side.
        let size: Int
        let colors: Int
        /// How far Stacks may be dealt out of the order the Picture peels in,
        /// in pixel layers.
        let scramble: Double
        /// Spots in the Waiting Area.
        let spots: Int
        /// The fewest and most pixels in a Stack.
        let stack: ClosedRange<Int>

        static func of(_ level: Int) -> Config {
            let size = LevelCurve.ramp(level, from: 16, to: 42)
            // Bigger Stacks in bigger Pictures, so a level stays a sitting.
            return Config(size: size, colors: LevelCurve.ramp(level, from: 4, to: 10),
                          scramble: 0.5 + 14 * LevelCurve.difficulty(level),
                          spots: LevelCurve.isChallenge(level) ? 4 : 5,
                          stack: size / 4...size + 4)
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

    let level: Int
    /// The emoji the Picture was made from.
    let subject: String
    let size: Int
    let palette: [RGB]
    /// Each pixel's color (nil = background, nothing to carry off).
    let target: [Int?]
    /// Pixels already carried off.
    private(set) var removed: [Bool]
    private(set) var pixelsLeft: Int
    /// Every exposed pixel.
    private var edge: [Int]
    /// Stacks waiting to be tapped, front first.
    private(set) var lanes: [[Stack]]
    private let start: [[Stack]]
    /// The Waiting Area: Stacks whose Ants are at work.
    private(set) var waiting: [Stack?]
    private(set) var taps = 0
    /// The most spots in use at once so far.
    private(set) var spotsUsed = 0

    // MARK: - Setup

    /// Deals Lanes for a Picture, always with a way to clear it.
    init(level: Int, config: Config, subject: String, palette: [RGB], target: [Int?], seed: UInt64) {
        var rng = SeededGenerator(seed: seed)
        var noise = config.scramble
        var tries = 0
        while true {
            let lanes = Self.deal(target: target, size: config.size, stack: config.stack, scramble: noise, rng: &rng)
            self.init(size: config.size, target: target, lanes: lanes, palette: palette, level: level, subject: subject, spots: config.spots)
            // Solved with two spots to spare, so three stars are always possible.
            if solvedGreedily(spots: config.spots - 2) { return }
            tries += 1
            // A board that keeps failing gets dealt closer to peel order.
            if tries % 4 == 0 { noise *= 0.85 }
        }
    }

    /// A game on hand-made Lanes.
    init(size: Int, target: [Int?], lanes: [[Stack]], palette: [RGB] = [], level: Int = 1, subject: String = "🧪", spots: Int = 5) {
        self.level = level
        self.subject = subject
        self.size = size
        self.target = target
        self.palette = palette
        self.lanes = lanes
        start = lanes
        waiting = Array(repeating: nil, count: spots)
        let removed = target.map { $0 == nil }
        self.removed = removed
        pixelsLeft = removed.count { !$0 }
        edge = target.indices.filter { Self.isExposed($0, removed: removed, size: size) }
    }

    func restarted() -> Self {
        Self(size: size, target: target, lanes: start, palette: palette, level: level, subject: subject, spots: waiting.count)
    }

    /// Splits each color into Stacks, orders them by how deep
    /// in the Picture their pixels sit (plus some noise), and deals them into
    /// the Lanes in turn.
    private static func deal(target: [Int?], size: Int, stack: ClosedRange<Int>, scramble: Double, rng: inout SeededGenerator) -> [[Stack]] {
        let depth = peelDepth(target: target, size: size)
        var stacks: [(Stack, Double)] = []
        let colors = Set(target.compactMap { $0 }).sorted()
        for c in colors {
            let pixels = target.indices.filter { target[$0] == c }.sorted { depth[$0] < depth[$1] }
            var i = 0
            while i < pixels.count {
                let left = pixels.count - i
                let (low, high) = (stack.lowerBound, stack.upperBound)
                var n = left <= high ? left : Int.random(in: low...high, using: &rng)
                if (1..<low).contains(left - n) { n = left - low } // don't leave a tiny last Stack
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
    var isWon: Bool { pixelsLeft == 0 }
    /// The Waiting Area is full and none of its Stacks can reach its color.
    var isLost: Bool { !isWon && !hasFreeSpot && !isWorking }
    var hasFreeSpot: Bool { waiting.contains(nil) }
    /// Some Stack in the Waiting Area has a pixel to fetch.
    var isWorking: Bool { waiting.contains { $0.map { canWork($0.color) } ?? false } }
    /// Three for never using two of the spots, two for never using one.
    var stars: Int { min(3, max(1, 1 + waiting.count - spotsUsed)) }

    /// A pixel still in the Picture that touches the outside: the edge, the
    /// background, or a pixel already carried off.
    func isExposed(_ i: Int) -> Bool { Self.isExposed(i, removed: removed, size: size) }

    private static func isExposed(_ i: Int, removed: [Bool], size: Int) -> Bool {
        guard !removed[i] else { return false }
        let r = i / size, c = i % size
        if r == 0 || c == 0 || r == size - 1 || c == size - 1 { return true }
        return removed[i - 1] || removed[i + 1] || removed[i - size] || removed[i + size]
    }

    func canWork(_ color: Int) -> Bool { edge.contains { target[$0] == color } }

    func canTap(_ lane: Int) -> Bool {
        !isWon && hasFreeSpot && lanes.indices.contains(lane) && !lanes[lane].isEmpty
    }

    // MARK: - Play

    /// Moves a Lane's front Stack into the first free spot; returns the spot.
    @discardableResult
    mutating func tap(_ lane: Int) -> Int? {
        guard canTap(lane), let spot = waiting.firstIndex(of: nil) else { return nil }
        waiting[spot] = lanes[lane].removeFirst()
        spotsUsed = max(spotsUsed, waiting.count { $0 != nil })
        taps += 1
        return spot
    }

    /// Where an Ant from `spot` starts, in pixel units below the Picture.
    private func anchor(_ spot: Int) -> (x: Double, y: Double) {
        ((Double(spot) + 0.5) * Double(size) / Double(waiting.count), Double(size) + 2)
    }

    /// Every Stack in the Waiting Area sends one Ant to the nearest exposed
    /// pixel of its color.
    @discardableResult
    mutating func step() -> [Take] {
        guard !isWon else { return [] }
        var takes: [Take] = []
        for spot in waiting.indices {
            guard let stack = waiting[spot] else { continue }
            let a = anchor(spot)
            func distance(_ p: Int) -> Double { pow(Double(p % size) + 0.5 - a.x, 2) + pow(Double(p / size) + 0.5 - a.y, 2) }
            guard let pixel = edge.filter({ target[$0] == stack.color }).min(by: { distance($0) < distance($1) }) else { continue }
            carryOff(pixel)
            takes.append(Take(spot: spot, pixel: pixel, color: stack.color))
            waiting[spot]!.count -= 1
            if waiting[spot]!.count == 0 { waiting[spot] = nil }
        }
        return takes
    }

    private mutating func carryOff(_ pixel: Int) {
        removed[pixel] = true
        pixelsLeft -= 1
        edge.removeAll { $0 == pixel }
        for n in Self.neighbors(pixel, size: size) where !removed[n] && !edge.contains(n) { edge.append(n) }
    }

    // MARK: - Solvability

    /// Plays it through with `greedyTap`, letting Ants work in between, with
    /// only some of the spots if given.
    func solvedGreedily(spots: Int? = nil) -> Bool {
        var e = self
        e.waiting = Array(repeating: nil, count: spots ?? waiting.count)
        var guardSteps = 0
        while !e.isWon, !e.isLost, guardSteps < 100_000 {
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
        let exposedCount = Dictionary(edge.map { (target[$0]!, 1) }, uniquingKeysWith: +)
        let working = Set(waiting.compactMap { $0?.color })
        let options = lanes.indices.filter { canTap($0) && exposedCount[lanes[$0][0].color, default: 0] > 0 }
        // Two Stacks of one color would compete for the same pixels.
        let fresh = options.filter { !working.contains(lanes[$0][0].color) }
        return (fresh.isEmpty ? options : fresh).max { exposedCount[lanes[$0][0].color]! < exposedCount[lanes[$1][0].color]! }
    }
}

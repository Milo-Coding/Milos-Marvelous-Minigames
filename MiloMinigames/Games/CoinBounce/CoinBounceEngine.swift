import Foundation

/// Coins bounce in an open-topped drum and pay each time they hit a Pad.
/// Cash buys Pads, Coins and Merges; earning the goal before time runs out
/// wins. Positions are in field units, 100 × 136.
struct CoinBounceEngine: Codable, Equatable, Sendable {
    struct Point: Equatable, Sendable {
        var x: Double
        var y: Double
        init(_ x: Double, _ y: Double) { self.x = x; self.y = y }
    }

    /// Copper up to Diamond.
    enum Kind: Int, Codable, CaseIterable, Sendable {
        case copper, gold, emerald, sapphire, ruby, diamond
        /// What it pays per hit: each kind three times the one before.
        var value: Int { [1, 3, 9, 27, 81, 243][rawValue] }
        var title: String { ["Copper", "Gold", "Emerald", "Sapphire", "Ruby", "Diamond"][rawValue] }
        var radius: Double { 3.3 + Double(rawValue) * 0.3 }
        var next: Kind? { Kind(rawValue: rawValue + 1) }
    }

    struct Coin: Codable, Equatable, Sendable, Identifiable {
        enum State: String, Codable, Sendable {
            /// In the machine, waiting for the belt.
            case queued
            case belt
            /// Dropping into, or bouncing in, the drum.
            case drum
            /// Hopped over the lip: falls past the drum, then queues again.
            case loose
        }
        let id: Int
        var kind = Kind.copper
        var state = State.queued
        var x = Belt.from
        var y = Belt.y
        var vx = 0.0
        var vy = 0.0
        /// Seconds until it can be paid again.
        var rest = 0.0
    }

    /// One wall of the drum, with its inward normal and where its Pad sits.
    struct Wall: Sendable {
        let a: Point
        let b: Point
        let n: Point
        let padA: Point
        let padB: Point

        init(_ a: Point, _ b: Point) {
            let dx = b.x - a.x, dy = b.y - a.y, len = hypot(dx, dy)
            let t = Point(dx / len, dy / len), n = Point(dy / len, -dx / len)
            let mid = Point((a.x + b.x) / 2 + n.x * 2.6, (a.y + b.y) / 2 + n.y * 2.6), half = len / 2 - 4
            self.a = a
            self.b = b
            self.n = n
            padA = Point(mid.x - t.x * half, mid.y - t.y * half)
            padB = Point(mid.x + t.x * half, mid.y + t.y * half)
        }
    }

    /// Coins ride the belt from the machine and drop off its end.
    enum Belt {
        static let y = 26.0, from = 14.0, to = 46.0, speed = 45.0, gap = 0.45
    }

    /// A Coin hit a Pad.
    struct Payment: Equatable, Sendable {
        let amount: Int
        let x: Double
        let y: Double
        let pad: Int
    }

    struct Merged: Equatable, Sendable {
        let coin: Coin
        /// Where the Coin that's gone was.
        let from: Point
    }

    static let width = 100.0, height = 136.0
    static let startCoins = 3, maxCoins = 12, maxPads = 5
    static let padRadius = 1.4
    /// From the left lip around the bottom to the right lip.
    static let drum = [Point(36, 42), Point(13, 62), Point(13, 102), Point(36, 125),
                       Point(64, 125), Point(87, 102), Point(87, 62), Point(64, 42)]
    static let walls = zip(drum, drum.dropFirst()).map { Wall($0, $1) }
    /// The walls Pads go on, in the order they're bought.
    static let padWalls = [3, 2, 4, 1, 5]

    private static let step = 1.0 / 120
    private static let gravity = 220.0, wallBounce = 0.55, payRest = 0.12, maxSpeed = 210.0

    static func goal(_ d: PuzzleDifficulty) -> Int {
        switch d {
        case .easy: 2500
        case .medium: 5000
        case .hard: 10000
        }
    }
    static let timeLimit = 240.0

    let difficulty: PuzzleDifficulty
    private(set) var coins: [Coin] = []
    private(set) var pads = 1
    private(set) var cash = 0
    /// Everything paid so far; spending doesn't lower it.
    private(set) var earned = 0
    private(set) var timeLeft = Self.timeLimit
    private(set) var coinsBought = 0
    private(set) var merges = 0
    private var beltRest = 0.0
    private var nextID = 0
    private var rng: SeededGenerator

    init(difficulty: PuzzleDifficulty, seed: UInt64) {
        self.difficulty = difficulty
        rng = SeededGenerator(seed: seed)
        for _ in 0..<Self.startCoins { addCoin() }
    }

    var goal: Int { Self.goal(difficulty) }
    var isWon: Bool { earned >= goal }
    var isFinished: Bool { isWon || timeLeft <= 0 }
    var hasStarted: Bool { timeLeft < Self.timeLimit }

    // MARK: - Shop

    private static func price(_ base: Double, _ growth: Double, bought: Int) -> Int {
        Int((base * pow(growth, Double(bought))).rounded())
    }
    var padPrice: Int { Self.price(80, 2.2, bought: pads - 1) }
    var coinPrice: Int { Self.price(10, 1.18, bought: coinsBought) }
    var mergePrice: Int { Self.price(15, 1.2, bought: merges) }

    var padsFull: Bool { pads >= Self.maxPads }
    var coinsFull: Bool { coins.count >= Self.maxCoins }
    /// The lowest kind there are two of. Diamonds can't merge.
    var mergeKind: Kind? {
        Kind.allCases.first { k in k.next != nil && coins.count { $0.kind == k } >= 2 }
    }
    var canBuyPad: Bool { !isFinished && !padsFull && cash >= padPrice }
    var canBuyCoin: Bool { !isFinished && !coinsFull && cash >= coinPrice }
    var canMerge: Bool { !isFinished && mergeKind != nil && cash >= mergePrice }

    private mutating func addCoin() {
        coins.append(Coin(id: nextID))
        nextID += 1
    }

    @discardableResult
    mutating func buyPad() -> Bool {
        guard canBuyPad else { return false }
        cash -= padPrice
        pads += 1
        return true
    }

    @discardableResult
    mutating func buyCoin() -> Bool {
        guard canBuyCoin else { return false }
        cash -= coinPrice
        coinsBought += 1
        addCoin()
        return true
    }

    /// Two Coins of the lowest matching kind become one of the next.
    @discardableResult
    mutating func merge() -> Merged? {
        guard canMerge, let kind = mergeKind, let next = kind.next else { return nil }
        let pair = coins.indices.filter { coins[$0].kind == kind }
        // Keep one that's in the drum, so the new Coin is worth something at once.
        let keep = pair.first { coins[$0].state == .drum } ?? pair[0]
        let gone = pair.first { $0 != keep && coins[$0].state == .drum } ?? pair.first { $0 != keep }!
        cash -= mergePrice
        merges += 1
        coins[keep].kind = next
        let merged = Merged(coin: coins[keep], from: Point(coins[gone].x, coins[gone].y))
        coins.remove(at: gone)
        return merged
    }

    // MARK: - Clock

    /// Moves the game on, and returns what was paid.
    @discardableResult
    mutating func tick(_ seconds: Double) -> [Payment] {
        var paid: [Payment] = []
        var left = seconds
        while left > 1e-9, !isFinished {
            let dt = min(left, Self.step)
            left -= dt
            step(dt, &paid)
        }
        return paid
    }

    private mutating func step(_ dt: Double, _ paid: inout [Payment]) {
        timeLeft = max(0, timeLeft - dt)
        beltRest = max(0, beltRest - dt)
        for i in coins.indices { move(i, dt) }
        let inside = coins.indices.filter { coins[$0].state == .drum }
        for (k, i) in inside.enumerated() {
            for j in inside[(k + 1)...] { bump(i, j) }
        }
        for i in inside {
            for pad in 0..<pads { hitPad(i, pad, &paid) }
            for wall in Self.walls { hitWall(i, wall) }
        }
    }

    private mutating func move(_ i: Int, _ dt: Double) {
        var c = coins[i]
        defer { coins[i] = c }
        c.rest = max(0, c.rest - dt)
        if c.state == .queued {
            guard beltRest <= 0 else { return }
            beltRest = Belt.gap
            c.state = .belt
            c.x = Belt.from
        }
        if c.state == .belt {
            c.x += Belt.speed * dt
            c.y = Belt.y - c.kind.radius
            if c.x >= Belt.to {
                c.state = .drum
                c.vx = .random(in: 8...22, using: &rng)
                c.vy = 0
            }
            return
        }
        c.vy += Self.gravity * dt
        let speed = hypot(c.vx, c.vy)
        if speed > Self.maxSpeed {
            c.vx *= Self.maxSpeed / speed
            c.vy *= Self.maxSpeed / speed
        }
        c.x += c.vx * dt
        c.y += c.vy * dt
        let lipLeft = Self.drum[0], lipRight = Self.drum[7]
        if c.state == .drum, c.y < lipLeft.y, c.x < lipLeft.x || c.x > lipRight.x { c.state = .loose }
        if c.state == .loose, c.y > Self.height + c.kind.radius { c.state = .queued }
    }

    private mutating func bump(_ i: Int, _ j: Int) {
        let dx = coins[j].x - coins[i].x, dy = coins[j].y - coins[i].y, d = hypot(dx, dy)
        let gap = coins[i].kind.radius + coins[j].kind.radius - d
        guard gap > 0, d > 1e-6 else { return }
        let nx = dx / d, ny = dy / d
        coins[i].x -= nx * gap / 2
        coins[i].y -= ny * gap / 2
        coins[j].x += nx * gap / 2
        coins[j].y += ny * gap / 2
        let into = (coins[i].vx - coins[j].vx) * nx + (coins[i].vy - coins[j].vy) * ny
        guard into > 0 else { return }
        let push = into * 0.95
        coins[i].vx -= push * nx
        coins[i].vy -= push * ny
        coins[j].vx += push * nx
        coins[j].vy += push * ny
    }

    /// How far along a–b the point nearest `c` is, 0...1.
    private static func along(_ a: Point, _ b: Point, _ c: Coin) -> Double {
        let dx = b.x - a.x, dy = b.y - a.y
        return max(0, min(1, ((c.x - a.x) * dx + (c.y - a.y) * dy) / (dx * dx + dy * dy)))
    }

    /// A Pad throws the Coin back off its wall at a set speed, and pays.
    private mutating func hitPad(_ i: Int, _ pad: Int, _ paid: inout [Payment]) {
        let wall = Self.walls[Self.padWalls[pad]], n = wall.n
        var c = coins[i]
        let t = Self.along(wall.padA, wall.padB, c)
        let px = wall.padA.x + (wall.padB.x - wall.padA.x) * t, py = wall.padA.y + (wall.padB.y - wall.padA.y) * t
        let gap = c.kind.radius + Self.padRadius - hypot(c.x - px, c.y - py)
        guard gap > 0 else { return }
        defer { coins[i] = c }
        c.x += n.x * gap
        c.y += n.y * gap
        guard c.vx * n.x + c.vy * n.y < 0 else { return }
        let kick = [165.0, 145, 145, 105, 105][pad]
        let slide = (c.vy * n.x - c.vx * n.y) * 0.6 + .random(in: -28...28, using: &rng)
        c.vx = n.x * kick - n.y * slide
        c.vy = n.y * kick + n.x * slide - (pad >= 3 ? 50 : 0) // Side Pads toss up a little too.
        guard c.rest <= 0 else { return }
        c.rest = Self.payRest
        cash += c.kind.value
        earned += c.kind.value
        paid.append(Payment(amount: c.kind.value, x: px, y: py, pad: pad))
    }

    private mutating func hitWall(_ i: Int, _ wall: Wall) {
        var c = coins[i]
        let t = Self.along(wall.a, wall.b, c), r = c.kind.radius
        let dx = c.x - (wall.a.x + (wall.b.x - wall.a.x) * t), dy = c.y - (wall.a.y + (wall.b.y - wall.a.y) * t)
        var n = wall.n, gap = 0.0
        if t > 0, t < 1 {
            gap = r - (dx * n.x + dy * n.y) // Beside the wall: always push inward.
        } else {
            let d = hypot(dx, dy)
            guard d < r, d > 1e-6 else { return }
            n = Point(dx / d, dy / d)
            gap = r - d
        }
        guard gap > 0 else { return }
        c.x += n.x * gap
        c.y += n.y * gap
        let vn = c.vx * n.x + c.vy * n.y
        if vn < 0 {
            c.vx -= (1 + Self.wallBounce) * vn * n.x
            c.vy -= (1 + Self.wallBounce) * vn * n.y
        }
        coins[i] = c
    }

    // MARK: - Tests

    /// A game set up by hand, for tests.
    init(testing difficulty: PuzzleDifficulty, cash: Int = 0, earned: Int = 0, kinds: [Kind], timeLeft: Double = Self.timeLimit) {
        self.init(difficulty: difficulty, seed: 1)
        coins = kinds.enumerated().map { Coin(id: $0.offset, kind: $0.element) }
        nextID = kinds.count
        self.cash = cash
        self.earned = earned
        self.timeLeft = timeLeft
    }
}

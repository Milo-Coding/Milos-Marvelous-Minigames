import Foundation

/// Sand Fall: four-block pieces of one color fall into a 15×30 Well. A piece
/// that lands crumbles into sand, 4×4 grains per block, which slides and
/// settles. When one color's sand reaches from the left wall to the right
/// wall, all of that connected sand clears. Every 5 bands the pieces fall
/// faster; the game ends when a new piece has no room to appear.
struct SandFallEngine: RunEngine, WellEngine, Equatable {
    typealias Kind = StackFallEngine.Kind

    /// Small pieces in a wide Well: a piece holds too little sand to spread
    /// from wall to wall on its own, so dropping every piece in the middle
    /// doesn't keep clearing bands.
    static let columns = 15
    static let rows = 30
    static let grainsPerCell = 4
    /// The Well in grains.
    static let width = columns * grainsPerCell
    static let height = rows * grainsPerCell
    /// Seconds a landed piece waits before it crumbles.
    static let lockDelay = 0.4
    /// How many moves or turns may restart the lock wait for one piece.
    static let maxLockResets = 12
    /// Seconds per step of sand: each loose grain moves one grain a step.
    static let sandStep = 1.0 / 120
    static let bandsPerLevel = 5
    /// Which set of rules this engine plays. 3: bands pay more at higher
    /// levels, and the colors and starting level are picked separately. Older
    /// Bests are cleared, and older Saves don't load since they lack `colors`.
    static let rules = 3
    /// How many sand colors a run may have.
    static let colorChoices = 3...5
    static let previewCount = 2

    /// A grain byte: the low 3 bits are the color (1…5, 0 is empty), the
    /// next 2 a shade so the sand looks grainy.
    static func color(of grain: UInt8) -> UInt8 { grain & 0b111 }
    static func shade(of grain: UInt8) -> UInt8 { (grain >> 3) & 0b11 }

    /// A piece waiting to fall: its shape and sand color.
    struct Next: Codable, Equatable, Sendable {
        var kind: Kind
        var color: UInt8
    }

    /// The falling piece. `col` is in blocks, `y` (the top of its box) in
    /// grains, so it falls smoothly but moves sideways a block at a time.
    struct Piece: Codable, Equatable, Sendable {
        var kind: Kind
        var color: UInt8
        var rotation = 0
        var col: Int
        var y: Int

        /// Each block's left column (in blocks) and top row (in grains).
        var blocks: [(col: Int, y: Int)] {
            kind.cells(rotation: rotation).map { (col + $0.col, y + $0.row * SandFallEngine.grainsPerCell) }
        }

        /// A new piece, centered at the top of the Well.
        static func spawn(_ next: Next) -> Piece {
            let mid = SandFallEngine.columns / 2
            switch next.kind {
            case .i: return Piece(kind: next.kind, color: next.color, col: mid - 2, y: -SandFallEngine.grainsPerCell)
            default: return Piece(kind: next.kind, color: next.color, col: mid - 1, y: 0)
            }
        }
    }

    /// One band of sand that cleared.
    struct Clear: Equatable, Sendable {
        let color: UInt8
        /// Indices into `grains` of the sand that cleared.
        let grains: [Int]
        /// ×1 for the first band since the last piece landed, ×2 for the next…
        let chain: Int
        let level: Int
        var points: Int { grains.count * chain * level }
    }

    /// How many sand colors there are, the same all run. Each count keeps its
    /// own Best.
    let colors: Int
    let startLevel: Int
    /// Row by row from the top, `width` grains a row.
    private(set) var grains: [UInt8]
    private(set) var active: Piece
    /// Upcoming pieces, the next first.
    private(set) var queue: [Next] = []
    private(set) var score = 0
    private(set) var bands = 0
    /// Pieces landed so far.
    private(set) var locked = 0
    /// Bands cleared since the last piece landed.
    private(set) var chain = 0
    private(set) var isOver = false
    /// No grain moved on the last step, so stepping again would do nothing.
    private(set) var isSettled = true
    private var rng: SeededGenerator
    private var fallTimer = 0.0
    private var lockTimer = 0.0
    private var sandTimer = 0.0
    private var lockResets = 0
    private var lowestY: Int
    private var steps = 0

    // MARK: - Setup

    init(colors: Int, startLevel: Int = 1, seed: UInt64 = .random(in: .min ... .max)) {
        self.colors = colors
        self.startLevel = startLevel
        rng = SeededGenerator(seed: seed)
        grains = Array(repeating: 0, count: Self.width * Self.height)
        active = .spawn(Next(kind: .o, color: 1))
        lowestY = active.y
        refillQueue()
        spawn(takeNext())
    }

    /// A game with hand-made sand (rows of digits 1–5 and ".", one character
    /// a grain, bottom-aligned and left-aligned) and the given pieces coming
    /// next (for tests).
    init(sand rows: [String], next: [Next], colors: Int = 5, startLevel: Int = 1, seed: UInt64 = 1) {
        self.colors = colors
        self.startLevel = startLevel
        rng = SeededGenerator(seed: seed)
        var g = [UInt8](repeating: 0, count: Self.width * Self.height)
        for (i, line) in rows.reversed().enumerated() {
            for (x, ch) in line.enumerated() {
                if let v = ch.wholeNumberValue, (1...5).contains(v) {
                    g[(Self.height - 1 - i) * Self.width + x] = UInt8(v)
                }
            }
        }
        grains = g
        active = .spawn(next[0])
        lowestY = active.y
        queue = Array(next.dropFirst())
        refillQueue()
        spawn(next[0])
        isSettled = false
    }

    func restarted() -> SandFallEngine { SandFallEngine(colors: colors, startLevel: startLevel) }

    private mutating func refillQueue() {
        while queue.count < Kind.allCases.count + Self.previewCount {
            queue += Kind.allCases.shuffled(using: &rng).map {
                Next(kind: $0, color: UInt8(Int.random(in: 1...colors, using: &rng)))
            }
        }
    }

    private mutating func takeNext() -> Next {
        let n = queue.removeFirst()
        refillQueue()
        return n
    }

    private mutating func spawn(_ next: Next) {
        active = .spawn(next)
        fallTimer = 0
        lockTimer = 0
        lockResets = 0
        lowestY = active.y
        if !fits(active) { isOver = true }
    }

    // MARK: - State

    var isFinished: Bool { isOver }
    var hasStarted: Bool { locked > 0 }
    var bestKey: String { "\(colors)" }
    var level: Int { startLevel + bands / Self.bandsPerLevel }
    var next: [Next] { Array(queue.prefix(Self.previewCount)) }

    /// Seconds per block of falling: 0.8 at level 1, shrinking to 0.1.
    static func fallInterval(level: Int) -> Double {
        max(0.1, 0.8 * pow(0.85, Double(level - 1)))
    }

    func grain(x: Int, y: Int) -> UInt8 { grains[y * Self.width + x] }

    func fits(_ p: Piece) -> Bool {
        let n = Self.grainsPerCell
        for b in p.blocks {
            guard b.col >= 0, b.col < Self.columns, b.y + n <= Self.height else { return false }
            for y in max(0, b.y)..<(b.y + n) where y >= 0 {
                let row = y * Self.width + b.col * n
                for i in row..<(row + n) where grains[i] != 0 { return false }
            }
        }
        return true
    }

    var isGrounded: Bool {
        var p = active
        p.y += 1
        return !fits(p)
    }

    // MARK: - Moves

    @discardableResult
    mutating func move(by cols: Int) -> Bool {
        guard !isOver else { return false }
        var p = active
        p.col += cols
        guard fits(p) else { return false }
        active = p
        shifted()
        return true
    }

    /// A quarter turn clockwise, shifting sideways or up a little if blocked.
    @discardableResult
    mutating func rotate() -> Bool {
        guard !isOver, active.kind != .o else { return false }
        let n = Self.grainsPerCell
        for (dc, dy) in [(0, 0), (-1, 0), (1, 0), (-2, 0), (2, 0), (0, -n / 2), (0, -n)] {
            var p = active
            p.rotation = (p.rotation + 1) % 4
            p.col += dc
            p.y += dy
            if fits(p) {
                active = p
                shifted()
                return true
            }
        }
        return false
    }

    private mutating func shifted() {
        if active.y > lowestY {
            lowestY = active.y
            lockResets = 0
        }
        if lockResets < Self.maxLockResets {
            if lockTimer > 0 { lockResets += 1 }
            lockTimer = 0
        }
    }

    /// One block down (or less, if it lands sooner).
    @discardableResult
    mutating func softDrop() -> Bool {
        guard !isOver, !isGrounded else { return false }
        for _ in 0..<Self.grainsPerCell where !isGrounded { active.y += 1 }
        fallTimer = 0
        shifted()
        return true
    }

    /// Straight down, crumbling into sand at once.
    @discardableResult
    mutating func hardDrop() -> [Clear] {
        guard !isOver else { return [] }
        while !isGrounded { active.y += 1 }
        return lock()
    }

    /// Lets `seconds` pass: sand slides, the piece falls, and a landed piece
    /// crumbles once its wait runs out. Returns the bands that cleared.
    @discardableResult
    mutating func tick(_ seconds: Double) -> [Clear] {
        guard !isOver else { return [] }
        var clears: [Clear] = []
        sandTimer += seconds
        var budget = 8
        while sandTimer >= Self.sandStep, budget > 0 {
            sandTimer -= Self.sandStep
            budget -= 1
            if isSettled { continue }
            if stepSand() { clears += clearBands() }
        }
        if budget == 0 { sandTimer = 0 }

        if isGrounded {
            fallTimer = 0
            lockTimer += seconds
            if lockTimer >= Self.lockDelay { clears += lock() }
            return clears
        }
        fallTimer += seconds
        let interval = Self.fallInterval(level: level) / Double(Self.grainsPerCell)
        while fallTimer >= interval, !isGrounded {
            fallTimer -= interval
            active.y += 1
            if active.y > lowestY {
                lowestY = active.y
                lockResets = 0
            }
        }
        if isGrounded { fallTimer = 0 }
        return clears
    }

    /// Turns the piece into sand and brings the next piece.
    private mutating func lock() -> [Clear] {
        let n = Self.grainsPerCell
        var outside = false
        for b in active.blocks {
            for y in b.y..<(b.y + n) {
                guard y >= 0 else { outside = true; continue }
                for x in (b.col * n)..<(b.col * n + n) {
                    let shade = UInt8(rng.next() & 0b11)
                    grains[y * Self.width + x] = active.color | shade << 3
                }
            }
        }
        locked += 1
        chain = 0
        isSettled = false
        if outside {
            isOver = true
            return []
        }
        let clears = clearBands()
        spawn(takeNext())
        return clears
    }

    // MARK: - Sand

    /// Moves every loose grain one step: straight down if it can, else
    /// diagonally down to either side where there's a drop. Returns whether anything moved.
    @discardableResult
    mutating func stepSand() -> Bool {
        let w = Self.width
        var moved = false
        steps &+= 1
        let leftFirst = steps % 2 == 0
        let n = Self.grainsPerCell
        // Sand can't flow into the falling piece.
        let blocks = isOver ? [] : active.blocks
        func open(_ x: Int, _ y: Int) -> Bool {
            guard x >= 0, x < w, grains[y * w + x] == 0 else { return false }
            for b in blocks where x / n == b.col && y >= b.y && y < b.y + n { return false }
            return true
        }
        // A grain only slides diagonally where it could keep falling, so
        // piles keep a steep slope instead of spreading flat across the Well.
        func slides(_ x: Int, _ y: Int) -> Bool {
            open(x, y + 1) && (y + 2 >= Self.height || open(x, y + 2))
        }
        for y in stride(from: Self.height - 2, through: 0, by: -1) {
            for i in 0..<w {
                let x = leftFirst ? i : w - 1 - i
                let g = grains[y * w + x]
                guard g != 0 else { continue }
                var to: Int?
                if open(x, y + 1) {
                    to = x
                } else {
                    let first = rng.next() & 1 == 0 ? -1 : 1
                    if slides(x + first, y) {
                        to = x + first
                    } else if slides(x - first, y) {
                        to = x - first
                    }
                }
                if let to {
                    grains[y * w + x] = 0
                    grains[(y + 1) * w + to] = g
                    moved = true
                }
            }
        }
        isSettled = !moved
        return moved
    }

    /// Steps the sand until it stops (for tests), returning what cleared.
    @discardableResult
    mutating func settle() -> [Clear] {
        var clears = clearBands()
        for _ in 0..<(Self.height * 4) {
            guard stepSand() else { break }
            clears += clearBands()
        }
        return clears
    }

    /// Clears every patch of one color that touches both walls, scoring the
    /// grains in it times the chain.
    private mutating func clearBands() -> [Clear] {
        let w = Self.width, h = Self.height
        var clears: [Clear] = []
        var seen = [Bool](repeating: false, count: grains.count)
        for y in 0..<h {
            let start = y * w
            let color = Self.color(of: grains[start])
            guard color != 0, !seen[start] else { continue }
            // Quick out: this color must touch the right wall somewhere.
            guard (0..<h).contains(where: { Self.color(of: grains[$0 * w + w - 1]) == color }) else { continue }
            var patch: [Int] = []
            var stack = [start]
            seen[start] = true
            var reachesRight = false
            while let i = stack.popLast() {
                patch.append(i)
                let x = i % w, yy = i / w
                if x == w - 1 { reachesRight = true }
                for dy in -1...1 {
                    for dx in -1...1 where dx != 0 || dy != 0 {
                        let nx = x + dx, ny = yy + dy
                        guard nx >= 0, nx < w, ny >= 0, ny < h else { continue }
                        let j = ny * w + nx
                        if !seen[j], Self.color(of: grains[j]) == color {
                            seen[j] = true
                            stack.append(j)
                        }
                    }
                }
            }
            if reachesRight {
                chain += 1
                let clear = Clear(color: color, grains: patch.sorted(), chain: chain, level: level)
                for i in patch { grains[i] = 0 }
                score += clear.points
                bands += 1
                isSettled = false
                clears.append(clear)
            }
        }
        return clears
    }
}

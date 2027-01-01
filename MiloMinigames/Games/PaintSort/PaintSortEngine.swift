import Foundation

/// Paint Sort: vials hold up to 4 layers of paint. Pour the run of one color
/// on top of a vial onto a vial whose top is the same color, or into an empty
/// one, as much as fits. Sort every color into its own vial. Some layers start
/// hidden, and show once they reach the top.
struct PaintSortEngine: LevelEngine, Equatable {
    static let canLose = false
    static let capacity = 4

    struct Config: Equatable, Sendable {
        let colors: Int
        let emptyVials: Int

        /// How many vials show only their top color.
        let hiddenVials: Int

        static func of(level: Int) -> Config {
            let colors = LevelCurve.ramp(level, from: 3, to: 12)
            // A Challenge hides every vial. Elsewhere hiding starts at level 16.
            let hidden = LevelCurve.isChallenge(level) ? colors
                : level < 16 ? 0 : Int((Double(colors) * (0.15 + 0.5 * LevelCurve.difficulty(level))).rounded())
            return Config(colors: colors, emptyVials: 2, hiddenVials: hidden)
        }
    }

    enum PourError: Error, Equatable { case illegal }

    let level: Int
    /// Each vial's layers, bottom first.
    private(set) var vials: [[Int]]
    /// How many of each vial's bottom layers are still hidden.
    private(set) var hidden: [Int]
    /// Pours made, those undone included.
    private(set) var moveCount = 0
    /// A near-perfect number of pours, which the Stars are measured against.
    let par: Int
    /// Earlier boards, newest last, for unlimited Undo.
    private var history: [[[Int]]] = []
    private let start: [[Int]]
    private let startHidden: [Int]

    // MARK: - Setup

    init(level: Int) {
        var rng = SeededGenerator(seed: LevelCurve.seed(level, gameID: "paintSort"))
        let c = Config.of(level: level)
        while true {
            let dealt = Self.deal(c, rng: &rng)
            guard let par = Self.shortest(dealt) else { continue }
            let covered = Set((0..<c.colors).shuffled(using: &rng).prefix(c.hiddenVials))
            self.init(level: level, vials: dealt, hidden: dealt.indices.map { covered.contains($0) ? Self.capacity - 1 : 0 }, par: par)
            return
        }
    }

    /// A game on hand-made vials (for tests).
    init(level: Int = 1, vials: [[Int]], hidden: [Int]? = nil, par: Int = 1) {
        self.level = level
        self.vials = vials
        self.hidden = hidden ?? vials.map { _ in 0 }
        self.par = par
        start = vials
        startHidden = self.hidden
        for i in vials.indices { reveal(i) }
    }

    /// Shuffles 4 layers of each color into full vials, plus empty ones,
    /// with no vial already sorted.
    private static func deal(_ c: Config, rng: inout SeededGenerator) -> [[Int]] {
        var layers = (0..<c.colors).flatMap { [Int](repeating: $0, count: capacity) }
        while true {
            layers.shuffle(using: &rng)
            let vials = (0..<c.colors).map { Array(layers[($0 * capacity)..<(($0 + 1) * capacity)]) }
            guard !vials.contains(where: { Set($0).count == 1 }) else { continue }
            return vials + Array(repeating: [], count: c.emptyVials)
        }
    }

    // MARK: - State

    /// Every vial is empty or full of one color.
    var isWon: Bool { vials.allSatisfy(Self.isDone) }
    var isLost: Bool { false }
    /// The most pours that still earn 3 and 2 Stars. Looking under hidden
    /// layers takes extra pours, so those levels allow more.
    var starLimits: (three: Int, two: Int) {
        let extra = startHidden.count { $0 > 0 }
        return (Int((Double(par) * 1.15).rounded(.up)) + extra, Int((Double(par) * 1.6).rounded(.up)) + extra * 2)
    }
    /// What finishing with this many pours would earn.
    var stars: Int { moveCount <= starLimits.three ? 3 : moveCount <= starLimits.two ? 2 : 1 }
    var hasStarted: Bool { moveCount > 0 }
    /// Not won, and no pour is possible (Undo or Restart can still help).
    var isStuck: Bool { !isWon && !hasMove }
    var canUndo: Bool { !history.isEmpty && !isWon }
    var sortedVials: Int { vials.count { $0.count == Self.capacity && Set($0).count == 1 } }
    var colorCount: Int { Set(vials.joined()).count }

    static func isDone(_ v: [Int]) -> Bool { v.isEmpty || (v.count == capacity && Set(v).count == 1) }

    /// The color and length of the same-color run on top of a vial.
    func topRun(_ i: Int) -> (color: Int, count: Int)? {
        guard let top = vials[i].last else { return nil }
        return (top, vials[i].reversed().prefix { $0 == top }.count)
    }

    func canPour(from: Int, to: Int) -> Bool {
        Self.canPour(vials, from: from, to: to)
    }

    private static func canPour(_ vials: [[Int]], from: Int, to: Int) -> Bool {
        guard from != to, vials.indices.contains(from), vials.indices.contains(to) else { return false }
        guard let top = vials[from].last, vials[to].count < capacity else { return false }
        return vials[to].last.map { $0 == top } ?? true
    }

    var hasMove: Bool {
        vials.indices.contains { f in vials.indices.contains { canPour(from: f, to: $0) } }
    }

    // MARK: - Moves

    /// Pours from vial `from` onto vial `to`; returns how many layers moved.
    @discardableResult
    mutating func pour(from: Int, to: Int) throws -> Int {
        guard !isWon, canPour(from: from, to: to) else { throw PourError.illegal }
        history.append(vials)
        let moved = Self.apply(&vials, from: from, to: to)
        moveCount += 1
        reveal(from)
        return moved
    }

    private static func apply(_ vials: inout [[Int]], from: Int, to: Int) -> Int {
        let top = vials[from].last!
        let run = vials[from].reversed().prefix { $0 == top }.count
        let moved = min(run, capacity - vials[to].count)
        vials[from].removeLast(moved)
        vials[to] += Array(repeating: top, count: moved)
        return moved
    }

    /// Shows the top layer, and any under it of the same color. Hidden layers
    /// never move, so what has been seen stays seen through an Undo.
    private mutating func reveal(_ i: Int) {
        guard let run = topRun(i), hidden[i] >= vials[i].count else {
            hidden[i] = min(hidden[i], vials[i].count)
            return
        }
        hidden[i] = vials[i].count - run.count
    }

    mutating func undo() {
        guard canUndo else { return }
        vials = history.removeLast()
    }

    /// The board as it was dealt.
    func restarted() -> Self { PaintSortEngine(level: level, vials: start, hidden: startHidden, par: par) }

    // MARK: - Solvability

    /// About the fewest pours that sort `vials`, or nil if no way was found.
    /// A beam search: every step keeps the boards with the fewest runs of
    /// color, since no pour can join more than two runs into one.
    static func shortest(_ vials: [[Int]], width: Int = 80) -> Int? {
        solution(for: vials, width: width)?.count
    }

    static func solution(for vials: [[Int]], width: Int = 80) -> [(Int, Int)]? {
        struct Node { var vials: [UInt32]; var runs: Int; var path: [(Int, Int)] }
        // A vial packed into a number: 4 bits a layer, top layer lowest, colors from 1.
        func packed(_ v: [Int]) -> UInt32 { v.reduce(0) { $0 << 4 | UInt32($1 + 1) } }
        func depth(_ v: UInt32) -> Int { (35 - v.leadingZeroBitCount) / 4 }
        func run(_ v: UInt32) -> Int {
            var n = 0, rest = v
            while rest != 0, rest & 15 == v & 15 { n += 1; rest >>= 4 }
            return n
        }
        func done(_ v: UInt32) -> Bool { v == 0 || (depth(v) == capacity && run(v) == capacity) }
        func runs(_ v: [UInt32]) -> Int {
            v.reduce(0) { total, vial in
                var n = 0, rest = vial
                while rest != 0 { n += 1; rest >>= UInt32(4 * run(rest)) }
                return total + n
            }
        }
        let start = vials.map(packed)
        var beam = [Node(vials: start, runs: runs(start), path: [])]
        var seen: Set<[UInt32]> = [start.sorted()]
        for _ in 0..<(vials.count * capacity * 2) {
            var next: [Node] = []
            for node in beam {
                if node.vials.allSatisfy(done) { return node.path }
                for f in node.vials.indices where !done(node.vials[f]) {
                    let from = node.vials[f], top = from & 15, count = run(from)
                    let uniform = count == depth(from)
                    var triedEmpty = false
                    for t in node.vials.indices where t != f {
                        let to = node.vials[t]
                        if to == 0 {
                            // Moving a one-color vial into an empty one gains
                            // nothing, and all empty vials are alike.
                            if uniform || triedEmpty { continue }
                            triedEmpty = true
                        } else if to & 15 != top || depth(to) == capacity { continue }
                        let moved = min(count, capacity - depth(to))
                        var v = node.vials
                        v[f] = from >> UInt32(4 * moved)
                        for _ in 0..<moved { v[t] = v[t] << 4 | top }
                        guard seen.insert(v.sorted()).inserted else { continue }
                        let joined = moved == count && to != 0
                        next.append(Node(vials: v, runs: node.runs - (joined ? 1 : 0) + (moved < count ? 1 : 0), path: node.path + [(f, t)]))
                    }
                }
            }
            guard !next.isEmpty else { return nil }
            // Fewest runs first; on a tie, the order they were found in.
            beam = next.enumerated().sorted { ($0.element.runs, $0.offset) < ($1.element.runs, $1.offset) }.prefix(width).map(\.element)
        }
        return nil
    }
}

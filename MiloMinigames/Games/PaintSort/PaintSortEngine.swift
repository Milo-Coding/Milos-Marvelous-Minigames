import Foundation

/// Paint Sort: vials hold up to 4 layers of paint. Pour the run of one color
/// on top of a vial onto a vial whose top is the same color, or into an empty
/// one, as much as fits. Sort every color into its own vial.
struct PaintSortEngine: Codable, Equatable, Sendable {
    static let capacity = 4

    struct Config: Equatable, Sendable {
        let colors: Int
        let emptyVials: Int

        static func of(_ d: PuzzleDifficulty) -> Config {
            switch d {
            case .easy: Config(colors: 5, emptyVials: 2)
            case .medium: Config(colors: 8, emptyVials: 2)
            case .hard: Config(colors: 11, emptyVials: 2)
            }
        }
    }

    enum PourError: Error, Equatable { case illegal }

    let difficulty: PuzzleDifficulty
    /// Each vial's layers, bottom first.
    private(set) var vials: [[Int]]
    private(set) var moveCount = 0
    /// Earlier boards, newest last, for unlimited Undo.
    private var history: [[[Int]]] = []
    private let start: [[Int]]

    // MARK: - Setup

    init(difficulty: PuzzleDifficulty, seed: UInt64) {
        self.difficulty = difficulty
        var rng = SeededGenerator(seed: seed)
        let c = Config.of(difficulty)
        while true {
            let dealt = Self.deal(c, rng: &rng)
            if Self.solution(for: dealt) != nil {
                vials = dealt
                start = dealt
                return
            }
        }
    }

    /// A game on hand-made vials (for tests).
    init(vials: [[Int]]) {
        difficulty = .easy
        self.vials = vials
        start = vials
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
    var isFinished: Bool { isWon }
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

    mutating func undo() {
        guard canUndo else { return }
        vials = history.removeLast()
        moveCount += 1
    }

    /// The board this game was dealt.
    mutating func restart() {
        vials = start
        history = []
        moveCount = 0
    }

    // MARK: - Solvability

    /// A list of pours that sorts `vials`, or nil if none was found within
    /// the search budget.
    static func solution(for vials: [[Int]], budget: Int = 200_000) -> [(Int, Int)]? {
        var seen = Set<String>()
        var nodes = 0
        var path: [(Int, Int)] = []
        func key(_ v: [[Int]]) -> String {
            v.map { $0.map(String.init).joined(separator: ",") }.sorted().joined(separator: "|")
        }
        func search(_ v: [[Int]]) -> Bool {
            if v.allSatisfy(isDone) { return true }
            nodes += 1
            guard nodes < budget, seen.insert(key(v)).inserted else { return false }
            var moves: [(Int, Int, Int)] = []
            for f in v.indices where !v[f].isEmpty && !isDone(v[f]) {
                let uniform = Set(v[f]).count == 1
                var triedEmpty = false
                for t in v.indices where canPour(v, from: f, to: t) {
                    if v[t].isEmpty {
                        // Moving a one-color vial into an empty one gains nothing,
                        // and all empty vials are alike.
                        if uniform || triedEmpty { continue }
                        triedEmpty = true
                    }
                    // Prefer pours onto matching paint, then those that empty a vial.
                    var score = v[t].isEmpty ? 0 : 2
                    let top = v[f].last!
                    if v[f].allSatisfy({ $0 == top }) { score += 1 }
                    moves.append((f, t, score))
                }
            }
            for (f, t, _) in moves.sorted(by: { $0.2 > $1.2 }) {
                var next = v
                _ = apply(&next, from: f, to: t)
                path.append((f, t))
                if search(next) { return true }
                path.removeLast()
            }
            return false
        }
        return search(vials) ? path : nil
    }
}

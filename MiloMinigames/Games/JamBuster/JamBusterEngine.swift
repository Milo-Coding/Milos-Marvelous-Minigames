import Foundation

/// Jam Buster: cars (2 cells) and trucks (3 cells) sit on a square grid,
/// each pointing up, down, left or right. Tapping a vehicle drives it
/// straight out off the edge, unless something is in its way: then it Bumps
/// and costs a Heart. Clear every vehicle; losing 3 Hearts ends the game.
struct JamBusterEngine: Codable, Equatable, Sendable {
    static let startingHearts = 3

    enum Direction: String, Codable, CaseIterable, Sendable {
        case up, down, left, right
        var step: (dr: Int, dc: Int) {
            switch self {
            case .up: (-1, 0)
            case .down: (1, 0)
            case .left: (0, -1)
            case .right: (0, 1)
            }
        }
    }

    struct Vehicle: Codable, Equatable, Hashable, Sendable, Identifiable {
        let id: Int
        /// The back end's cell.
        let row: Int
        let col: Int
        let length: Int
        let direction: Direction
        /// Index into the paint colors.
        let paint: Int

        /// Back to front.
        var cells: [(row: Int, col: Int)] {
            (0..<length).map { (row + $0 * direction.step.dr, col + $0 * direction.step.dc) }
        }
        var front: (row: Int, col: Int) { cells[length - 1] }
    }

    struct Config: Equatable, Sendable {
        let size: Int
        let vehicles: Int
        static func of(_ d: PuzzleDifficulty) -> Config {
            switch d {
            case .easy: Config(size: 6, vehicles: 10)
            case .medium: Config(size: 8, vehicles: 20)
            case .hard: Config(size: 10, vehicles: 32)
            }
        }
    }

    enum TapResult: Equatable, Sendable {
        /// Drove out.
        case escaped
        /// Hit this vehicle.
        case bumped(into: Int)
        case ignored
    }

    let difficulty: PuzzleDifficulty
    let size: Int
    private(set) var vehicles: [Vehicle]
    private(set) var hearts = startingHearts
    private(set) var taps = 0
    let total: Int

    // MARK: - Setup

    init(difficulty: PuzzleDifficulty, seed: UInt64) {
        let c = Config.of(difficulty)
        var rng = SeededGenerator(seed: seed)
        self.difficulty = difficulty
        size = c.size
        vehicles = Self.generate(size: c.size, count: c.vehicles, rng: &rng)
        total = vehicles.count
    }

    /// A game on hand-placed vehicles (for tests).
    init(size: Int, vehicles: [Vehicle]) {
        difficulty = .easy
        self.size = size
        self.vehicles = vehicles
        total = vehicles.count
    }

    /// Adds random vehicles one at a time, keeping each only if the whole
    /// lot can still be cleared in some order.
    private static func generate(size: Int, count: Int, rng: inout SeededGenerator) -> [Vehicle] {
        var placed: [Vehicle] = []
        var attempts = 0
        while placed.count < count, attempts < count * 200 {
            attempts += 1
            let length = Int.random(in: 0..<4, using: &rng) == 0 ? 3 : 2
            let direction = Direction.allCases.randomElement(using: &rng)!
            let v = Vehicle(id: placed.count, row: Int.random(in: 0..<size, using: &rng), col: Int.random(in: 0..<size, using: &rng),
                            length: length, direction: direction, paint: Int.random(in: 0..<8, using: &rng))
            guard v.cells.allSatisfy({ (0..<size).contains($0.row) && (0..<size).contains($0.col) }) else { continue }
            let taken = Set(placed.flatMap { $0.cells.map { $0.row * size + $0.col } })
            guard v.cells.allSatisfy({ !taken.contains($0.row * size + $0.col) }) else { continue }
            let trial = JamBusterEngine(size: size, vehicles: placed + [v])
            if trial.isSolvable { placed.append(v) }
        }
        return placed
    }

    // MARK: - State

    var isWon: Bool { vehicles.isEmpty }
    var isLost: Bool { hearts <= 0 && !isWon }
    var isFinished: Bool { isWon || isLost }
    var hasStarted: Bool { taps > 0 }
    var cleared: Int { total - vehicles.count }

    /// The first vehicle in `v`'s way, or nil if its path is clear.
    func blocker(of v: Vehicle) -> Vehicle? {
        var occupant: [Int: Vehicle] = [:]
        for other in vehicles where other.id != v.id {
            for c in other.cells { occupant[c.row * size + c.col] = other }
        }
        var (r, c) = v.front
        while true {
            r += v.direction.step.dr
            c += v.direction.step.dc
            guard (0..<size).contains(r), (0..<size).contains(c) else { return nil }
            if let o = occupant[r * size + c] { return o }
        }
    }

    /// Whether every vehicle can leave in some order.
    var isSolvable: Bool {
        var e = self
        while !e.vehicles.isEmpty {
            guard let free = e.vehicles.first(where: { e.blocker(of: $0) == nil }) else { return false }
            e.vehicles.removeAll { $0.id == free.id }
        }
        return true
    }

    // MARK: - Moves

    @discardableResult
    mutating func tap(_ id: Int) -> TapResult {
        guard !isFinished, let v = vehicles.first(where: { $0.id == id }) else { return .ignored }
        taps += 1
        if let b = blocker(of: v) {
            hearts -= 1
            return .bumped(into: b.id)
        }
        vehicles.removeAll { $0.id == id }
        return .escaped
    }
}

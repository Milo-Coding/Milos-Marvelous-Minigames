import Foundation

/// Jam Buster: cars (2 cells) and trucks (3 cells) sit on a square grid,
/// each pointing up, down, left or right. Tapping a vehicle drives it
/// straight out off the edge, unless something is in its way: then it Bumps
/// and costs a Heart. Clear every vehicle before the Hearts run out.
struct JamBusterEngine: Codable, Equatable, Sendable {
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

    /// What a level's board is made of.
    struct Config: Equatable, Sendable {
        let size: Int
        let vehicles: Int
        /// How many in 100 are trucks.
        let trucks: Int
        /// How many in 100 random spots with a clear way out are passed over,
        /// so that harder boards start with fewer free vehicles.
        let pickiness: Int
        let hearts: Int

        static func of(level: Int) -> Config {
            let size = LevelCurve.ramp(level, from: 5, to: 10)
            let density = 0.2 + 0.12 * LevelCurve.difficulty(level)
            return Config(size: size, vehicles: Int((Double(size * size) * density).rounded()),
                          trucks: level < 4 ? 0 : LevelCurve.ramp(level, from: 15, to: 35),
                          pickiness: LevelCurve.ramp(level, from: 0, to: 85),
                          hearts: LevelCurve.isChallenge(level) ? 1 : 3)
        }
    }

    enum TapResult: Equatable, Sendable {
        /// Drove out.
        case escaped
        /// Hit this vehicle.
        case bumped(into: Int)
        case ignored
    }

    let level: Int
    let size: Int
    private(set) var vehicles: [Vehicle]
    let startingHearts: Int
    private(set) var hearts: Int
    private(set) var taps = 0
    let total: Int

    // MARK: - Setup

    init(level: Int) {
        let c = Config.of(level: level)
        var rng = SeededGenerator(seed: LevelCurve.seed(level, gameID: "jamBuster"))
        self.level = level
        size = c.size
        startingHearts = c.hearts
        hearts = c.hearts
        vehicles = Self.generate(c, rng: &rng)
        total = vehicles.count
    }

    /// A game on hand-placed vehicles (for tests).
    init(size: Int, vehicles: [Vehicle], hearts: Int = 3) {
        level = 1
        self.size = size
        self.vehicles = vehicles
        startingHearts = hearts
        self.hearts = hearts
        total = vehicles.count
    }

    /// Adds random vehicles one at a time, keeping each only if the whole
    /// lot can still be cleared in some order.
    private static func generate(_ c: Config, rng: inout SeededGenerator) -> [Vehicle] {
        let size = c.size
        var placed: [Vehicle] = []
        var attempts = 0
        while placed.count < c.vehicles, attempts < c.vehicles * 200 {
            attempts += 1
            let length = Int.random(in: 0..<100, using: &rng) < c.trucks ? 3 : 2
            let direction = Direction.allCases.randomElement(using: &rng)!
            let v = Vehicle(id: placed.count, row: Int.random(in: 0..<size, using: &rng), col: Int.random(in: 0..<size, using: &rng),
                            length: length, direction: direction, paint: Int.random(in: 0..<8, using: &rng))
            guard v.cells.allSatisfy({ (0..<size).contains($0.row) && (0..<size).contains($0.col) }) else { continue }
            let taken = Set(placed.flatMap { $0.cells.map { $0.row * size + $0.col } })
            guard v.cells.allSatisfy({ !taken.contains($0.row * size + $0.col) }) else { continue }
            let trial = JamBusterEngine(size: size, vehicles: placed + [v])
            // Too many free vehicles make a board easy; late on, take what fits.
            if trial.blocker(of: v) == nil, attempts < c.vehicles * 100, Int.random(in: 0..<100, using: &rng) < c.pickiness { continue }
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
    /// 3 for a clean sweep, 2 after one Bump, 1 after more.
    var stars: Int { isWon ? max(1, 3 - (startingHearts - hearts)) : 0 }
    /// Vehicles that could drive out right now.
    var freeCount: Int { vehicles.count { blocker(of: $0) == nil } }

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

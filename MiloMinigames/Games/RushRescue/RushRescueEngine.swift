import Foundation

/// Rush Rescue: colored Vehicles (car, van, bus) sit on a square grid, each
/// pointing one way. Tapping a Vehicle with a clear path drives it off the
/// board and into the next free Bay; tapping a blocked one is a Bump and
/// costs a Heart. Passengers wait in one line: the front Passenger boards the
/// earliest-parked Vehicle of its color, and a full Vehicle leaves, freeing
/// its Bay. Rescue every Passenger and clear every Vehicle. The game is lost
/// after 3 Bumps, or when every Bay is full and none can take the front
/// Passenger.
///
/// Time is the UI's business: each `board()` lets one Passenger board.
struct RushRescueEngine: Codable, Equatable, Sendable {
    static let startingHearts = 3
    static let colorNames = ["red", "blue", "green", "yellow", "purple"]

    typealias Direction = JamBusterEngine.Direction

    struct Vehicle: Codable, Equatable, Hashable, Sendable, Identifiable {
        let id: Int
        /// The back end's cell.
        let row: Int
        let col: Int
        /// 2 (car), 3 (van) or 4 (bus).
        let length: Int
        let direction: Direction
        let color: Int

        /// Back to front.
        var cells: [(row: Int, col: Int)] {
            (0..<length).map { (row + $0 * direction.step.dr, col + $0 * direction.step.dc) }
        }
        var front: (row: Int, col: Int) { cells[length - 1] }
        /// Two seats per cell: a car has 4, a van 6, a bus 8.
        var seats: Int { length * 2 }
        var kind: String {
            switch length {
            case 2: "car"
            case 3: "van"
            default: "bus"
            }
        }
    }

    /// A Vehicle waiting in a Bay for its Passengers.
    struct Parked: Codable, Equatable, Hashable, Sendable {
        let vehicle: Vehicle
        var aboard: Int
        /// When it parked; the front Passenger boards the earliest one of its color.
        let order: Int
        var seatsLeft: Int { vehicle.seats - aboard }
    }

    struct Config: Equatable, Sendable {
        let size: Int
        let bays: Int
        let colors: Int
        let vehicles: Int
        /// Chance of a car, a van and a bus.
        let mix: [Double]
        /// How many Bays the generator's own play leaves free.
        let slack: Int

        static func of(_ d: PuzzleDifficulty) -> Config {
            switch d {
            case .easy: Config(size: 6, bays: 5, colors: 3, vehicles: 10, mix: [0.8, 0.2, 0], slack: 2)
            case .medium: Config(size: 7, bays: 5, colors: 4, vehicles: 13, mix: [0.45, 0.35, 0.2], slack: 1)
            case .hard: Config(size: 8, bays: 4, colors: 5, vehicles: 16, mix: [0.3, 0.4, 0.3], slack: 0)
            }
        }
    }

    enum TapResult: Equatable, Sendable {
        /// Drove out and parked in this Bay.
        case escaped(bay: Int)
        /// Hit this Vehicle.
        case bumped(into: Int)
        /// Its path is clear but every Bay is full: it wiggles and stays.
        case noBay
        case ignored
    }

    /// One Passenger getting on.
    struct Boarding: Equatable, Sendable {
        let bay: Int
        let color: Int
        /// The Vehicle is now full and has left its Bay.
        let departed: Bool
    }

    let difficulty: PuzzleDifficulty
    let size: Int
    private(set) var vehicles: [Vehicle]
    private(set) var bays: [Parked?]
    /// Passenger colors, front first.
    private(set) var line: [Int]
    private(set) var rescued = 0
    private(set) var hearts = startingHearts
    private(set) var taps = 0
    private var parkings = 0
    let totalVehicles: Int
    let totalPassengers: Int
    private let startVehicles: [Vehicle]
    private let startLine: [Int]

    // MARK: - Setup

    init(difficulty: PuzzleDifficulty, seed: UInt64) {
        let c = Config.of(difficulty)
        var rng = SeededGenerator(seed: seed)
        var dealt: (vehicles: [Vehicle], line: [Int])?
        while dealt == nil {
            let vehicles = Self.generateBoard(c, rng: &rng)
            let order = Self.escapeOrder(vehicles, size: c.size, rng: &rng)
            let line = Self.makeLine(order: order, maxParked: c.bays - c.slack, rng: &rng)
            let trial = RushRescueEngine(size: c.size, bays: c.bays, vehicles: vehicles, line: line)
            if trial.plays(order.map(\.id)) { dealt = (vehicles, line) }
        }
        self.init(difficulty: difficulty, size: c.size, bays: c.bays, vehicles: dealt!.vehicles, line: dealt!.line)
    }

    /// A game on hand-placed Vehicles and a hand-made line (for tests).
    init(difficulty: PuzzleDifficulty = .easy, size: Int, bays: Int, vehicles: [Vehicle], line: [Int]) {
        self.difficulty = difficulty
        self.size = size
        self.vehicles = vehicles
        self.bays = Array(repeating: nil, count: bays)
        self.line = line
        totalVehicles = vehicles.count
        totalPassengers = line.count
        startVehicles = vehicles
        startLine = line
    }

    /// Adds random Vehicles one at a time, keeping each only if the board can
    /// still be cleared in some order. Every color gets at least one Vehicle.
    private static func generateBoard(_ c: Config, rng: inout SeededGenerator) -> [Vehicle] {
        var placed: [Vehicle] = []
        var attempts = 0
        while placed.count < c.vehicles, attempts < c.vehicles * 300 {
            attempts += 1
            let roll = Double.random(in: 0..<1, using: &rng)
            let length = roll < c.mix[0] ? 2 : roll < c.mix[0] + c.mix[1] ? 3 : 4
            let color = placed.count < c.colors ? placed.count : Int.random(in: 0..<c.colors, using: &rng)
            let v = Vehicle(id: placed.count, row: Int.random(in: 0..<c.size, using: &rng), col: Int.random(in: 0..<c.size, using: &rng),
                            length: length, direction: Direction.allCases.randomElement(using: &rng)!, color: color)
            guard v.cells.allSatisfy({ (0..<c.size).contains($0.row) && (0..<c.size).contains($0.col) }) else { continue }
            let taken = Set(placed.flatMap { $0.cells.map { $0.row * c.size + $0.col } })
            guard v.cells.allSatisfy({ !taken.contains($0.row * c.size + $0.col) }) else { continue }
            let trial = RushRescueEngine(size: c.size, bays: 1, vehicles: placed + [v], line: [])
            if trial.isBoardSolvable { placed.append(v) }
        }
        return placed
    }

    /// A random order the board can be cleared in.
    private static func escapeOrder(_ vehicles: [Vehicle], size: Int, rng: inout SeededGenerator) -> [Vehicle] {
        var e = RushRescueEngine(size: size, bays: 1, vehicles: vehicles, line: [])
        var order: [Vehicle] = []
        while let free = e.vehicles.filter({ e.blocker(of: $0) == nil }).randomElement(using: &rng) {
            order.append(free)
            e.vehicles.removeAll { $0.id == free.id }
        }
        return order
    }

    /// Plays the Vehicles out in `order`, keeping at most `maxParked` parked,
    /// and between parkings lets a Passenger of a random parked color board.
    /// The Passengers that boarded, in turn, are the line.
    private static func makeLine(order: [Vehicle], maxParked: Int, rng: inout SeededGenerator) -> [Int] {
        var parked: [(color: Int, left: Int)] = []
        var next = 0
        var line: [Int] = []
        while next < order.count || !parked.isEmpty {
            let canPark = next < order.count && parked.count < max(maxParked, 1)
            if canPark && (parked.isEmpty || Bool.random(using: &rng)) {
                parked.append((order[next].color, order[next].seats))
                next += 1
                continue
            }
            let color = parked.randomElement(using: &rng)!.color
            let i = parked.firstIndex { $0.color == color }!
            line.append(color)
            parked[i].left -= 1
            if parked[i].left == 0 { parked.remove(at: i) }
        }
        return line
    }

    // MARK: - State

    var isWon: Bool { line.isEmpty && vehicles.isEmpty && bays.allSatisfy { $0 == nil } }
    /// Every Bay is full and none can take the front Passenger.
    var isStuck: Bool { !line.isEmpty && bays.allSatisfy { $0 != nil } && boardingBay == nil }
    var isLost: Bool { !isWon && (hearts <= 0 || isStuck) }
    var isFinished: Bool { isWon || isLost }
    var hasStarted: Bool { taps > 0 }
    var vehiclesCleared: Int { totalVehicles - vehicles.count }
    var hasFreeBay: Bool { bays.contains { $0 == nil } }

    /// The Bay the front Passenger would board: the earliest-parked Vehicle of
    /// its color.
    var boardingBay: Int? {
        guard let color = line.first else { return nil }
        return bays.indices
            .filter { bays[$0]?.vehicle.color == color }
            .min { bays[$0]!.order < bays[$1]!.order }
    }

    var canBoard: Bool { hearts > 0 && boardingBay != nil }

    /// The first Vehicle in `v`'s way, or nil if its path is clear.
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

    /// Whether every Vehicle can drive off the board in some order (ignoring
    /// Bays and Passengers).
    var isBoardSolvable: Bool {
        var e = self
        while !e.vehicles.isEmpty {
            guard let free = e.vehicles.first(where: { e.blocker(of: $0) == nil }) else { return false }
            e.vehicles.removeAll { $0.id == free.id }
        }
        return true
    }

    /// Whether tapping Vehicles in this order, letting Passengers board
    /// whenever they can, wins without a single wiggle or Bump.
    func plays(_ order: [Int]) -> Bool {
        var e = self
        e.settle()
        for id in order {
            guard case .escaped = e.tap(id) else { return false }
            e.settle()
        }
        return e.isWon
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
        guard let bay = bays.firstIndex(where: { $0 == nil }) else { return .noBay }
        vehicles.removeAll { $0.id == id }
        parkings += 1
        bays[bay] = Parked(vehicle: v, aboard: 0, order: parkings)
        return .escaped(bay: bay)
    }

    /// Lets the front Passenger board, if a Vehicle of its color is parked.
    @discardableResult
    mutating func board() -> Boarding? {
        guard canBoard, let bay = boardingBay, var p = bays[bay] else { return nil }
        let color = line.removeFirst()
        rescued += 1
        p.aboard += 1
        let departed = p.seatsLeft == 0
        bays[bay] = departed ? nil : p
        return Boarding(bay: bay, color: color, departed: departed)
    }

    /// Boards every Passenger that can board now.
    mutating func settle() {
        while board() != nil {}
    }

    /// Back to the board this game was dealt, with full Hearts.
    mutating func restart() {
        vehicles = startVehicles
        line = startLine
        bays = Array(repeating: nil, count: bays.count)
        rescued = 0
        hearts = Self.startingHearts
        taps = 0
        parkings = 0
    }
}

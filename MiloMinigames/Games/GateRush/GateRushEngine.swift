import Foundation

/// Gate Rush: a squad of shooters runs up an endless road, firing on its
/// own. The player steers it side to side through sliding Gates that add to,
/// take from, multiply or divide the squad, shoots Crates for upgrades, and
/// shoots down enemies before they reach the squad. Every few waves a Boss
/// comes. The run ends when the squad is down to nobody.
///
/// The road is `width` units wide and `height` tall, y growing downward;
/// everything ahead scrolls toward the squad, which stays at `squadY`.
struct GateRushEngine: Codable, Equatable, Sendable {
    static let width = 100.0
    static let height = 170.0
    static let squadY = 150.0
    static let startingSquad = 5
    static let maxSquad = 300
    /// Goes up when the rules change enough that old Bests can't be compared.
    static let rules = 2
    /// How often a green Gate multiplies instead of adding. Rare: doubling is
    /// what makes a run snowball.
    static let multiplyChance = 0.03
    /// Road units between one thing ahead and the next.
    static let segmentGap = 80.0
    /// Upgrade caps: once one is full its Crates stop coming.
    static let maxFireRate = 8
    static let maxDamage = 10
    static let maxSpread = 4
    /// A Boss after this many segments.
    static let segmentsPerBoss = 8
    static let bulletSpeed = 170.0
    /// How fast the squad can slide sideways, units a second.
    static let steerSpeed = 160.0

    // MARK: - Things on the road

    /// What a Gate does to the squad passing through it.
    enum Op: Codable, Equatable, Sendable {
        case add(Int), subtract(Int), multiply(Int), divide(Int)

        func apply(_ n: Int) -> Int {
            switch self {
            case .add(let k): n + k
            case .subtract(let k): n - k
            case .multiply(let k): n * k
            case .divide(let k): n / k
            }
        }

        var isGood: Bool {
            switch self {
            case .add, .multiply: true
            case .subtract, .divide: false
            }
        }

        var label: String {
            switch self {
            case .add(let k): "+\(k)"
            case .subtract(let k): "−\(k)"
            case .multiply(let k): "×\(k)"
            case .divide(let k): "÷\(k)"
            }
        }
    }

    /// A sliding gate: passing through it applies its Op once.
    struct Gate: Codable, Equatable, Sendable {
        var id: Int
        var op: Op
        var y: Double
        /// Center x, sliding between the walls.
        var x: Double
        var halfWidth = 15.0
        /// Units a second sideways; flips at the ends of its track.
        var slide: Double
        /// The stretch of road its center slides along.
        var minX = 15.0
        var maxX = 85.0
        var used = false
    }

    enum EnemyKind: Int, Codable, Sendable {
        case runner, brute, boss

        var radius: Double {
            switch self {
            case .runner: 3.2
            case .brute: 6.5
            case .boss: 16
            }
        }

        /// Shooters lost when it reaches the squad (a Boss: at least this many).
        var bite: Int {
            switch self {
            case .runner: 1
            case .brute: 6
            case .boss: 20
            }
        }

        var points: Int {
            switch self {
            case .runner: 10
            case .brute: 60
            case .boss: 600
            }
        }
    }

    struct Enemy: Codable, Equatable, Sendable {
        var id: Int
        var kind: EnemyKind
        var x: Double
        var y: Double
        var hp: Double
        var maxHP: Double
    }

    /// What shooting a Crate open gives.
    enum Reward: Int, Codable, CaseIterable, Sendable {
        /// More shots a second.
        case fireRate
        /// More damage per shot.
        case damage
        /// More bullets per volley, fanned wider.
        case spread
        /// Blocks the next hit.
        case shield
        /// More shooters.
        case recruits
    }

    struct Crate: Codable, Equatable, Sendable {
        var id: Int
        var reward: Reward
        var x: Double
        var y: Double
        var hp: Double
        static let halfSize = 6.5
    }

    struct Bullet: Codable, Equatable, Sendable {
        var x: Double
        var y: Double
        /// Sideways units a second, for the fan of a wide volley.
        var dx: Double
        var damage: Double
    }

    /// Something that just happened, for the view to flash.
    struct Event: Equatable, Sendable {
        enum Kind: Equatable, Sendable {
            case gate(Op), reward(Reward), lost(Int), shieldBlocked, killed(EnemyKind)
        }
        let kind: Kind
        let x: Double
        let y: Double
    }

    // MARK: - State

    let difficulty: PuzzleDifficulty
    private(set) var squad = startingSquad
    /// Center x of the squad.
    private(set) var squadX = width / 2
    /// Where the player is steering to.
    private(set) var targetX = width / 2
    private(set) var fireRateLevel = 0
    private(set) var damageLevel = 0
    private(set) var spreadLevel = 0
    private(set) var shields = 0
    /// Road covered, in units.
    private(set) var distance = 0.0
    private(set) var kills = 0
    private(set) var killPoints = 0
    /// Segments sent so far; every `segmentsPerBoss`th is a Boss.
    private(set) var segments = 0
    private(set) var bosses = 0
    private(set) var gates: [Gate] = []
    private(set) var enemies: [Enemy] = []
    private(set) var crates: [Crate] = []
    private(set) var bullets: [Bullet] = []
    private(set) var isOver = false
    private var nextSegmentAt = 30.0
    private var fireTimer = 0.0
    private var nextID = 0
    private var rng: SeededGenerator

    init(difficulty: PuzzleDifficulty, seed: UInt64) {
        self.difficulty = difficulty
        rng = SeededGenerator(seed: seed)
    }

    /// A road with only what the test puts on it; nothing new arrives.
    init(testing difficulty: PuzzleDifficulty = .medium, squad: Int = startingSquad) {
        self.difficulty = difficulty
        self.squad = squad
        rng = SeededGenerator(seed: 1)
        nextSegmentAt = .infinity
    }

    var isFinished: Bool { isOver }
    var hasStarted: Bool { distance > 0 }
    /// Distance in whole meters (10 units a meter) plus points for kills.
    var score: Int { Int(distance / 10) + killPoints }
    var meters: Int { Int(distance / 10) }
    /// The Boss on the road, if any.
    var boss: Enemy? { enemies.first { $0.kind == .boss } }

    // MARK: - Tuning

    /// Units a second the road scrolls: faster the further you get.
    var scrollSpeed: Double {
        let base: Double = switch difficulty {
        case .easy: 22
        case .medium: 26
        case .hard: 30
        }
        return base * min(1.8, 1 + distance / 12_000)
    }

    /// What each difficulty changes besides speed. Hard starts softer than
    /// Medium but scrolls faster, and toughens and bites faster, so it
    /// overtakes Medium partway through a run.
    private struct Tuning {
        /// How tough enemies start.
        let hp: Double
        /// How much tougher each segment makes them, compounding.
        let growth: Double
        /// Extra shooters a hit takes, as a share, per segment.
        let bite: Double
    }

    private var tuning: Tuning {
        switch difficulty {
        case .easy: Tuning(hp: 0.6, growth: 1.023, bite: 0.05)
        case .medium: Tuning(hp: 0.65, growth: 1.023, bite: 0.07)
        case .hard: Tuning(hp: 0.5, growth: 1.03, bite: 0.1)
        }
    }

    private var hpScale: Double {
        tuning.hp * (1 + Double(segments) * 0.12) * pow(tuning.growth, Double(segments))
    }

    /// Seconds between volleys.
    var fireInterval: Double { 0.32 * pow(0.87, Double(fireRateLevel)) }
    /// Bullets in one volley: always odd, so one flies straight ahead.
    var volleySize: Int {
        let n = min(squad, 3 + spreadLevel * 2)
        return n.isMultiple(of: 2) ? n - 1 : n
    }
    /// Every shooter adds firepower; a volley shares it among its bullets.
    var volleyDamage: Double { Double(squad) * (1 + 0.3 * Double(damageLevel)) * 0.6 }
    /// How far the squad reaches either side of its center.
    var squadRadius: Double { min(16, 3 + sqrt(Double(squad)) * 1.1) }

    // MARK: - Steering

    /// Steers the squad toward `x`; it slides there over the next frames.
    mutating func steer(to x: Double) {
        targetX = min(Self.width - 4, max(4, x))
    }

    // MARK: - Time

    /// Lets `seconds` pass. Returns what happened, for the view.
    @discardableResult
    mutating func tick(_ seconds: Double) -> [Event] {
        guard !isOver, seconds > 0 else { return [] }
        var events: [Event] = []
        let dt = min(seconds, 0.05)
        let scroll = scrollSpeed * dt
        distance += scroll

        // Steer.
        let step = Self.steerSpeed * dt
        squadX += max(-step, min(step, targetX - squadX))

        // Spawn what's next.
        while distance >= nextSegmentAt {
            spawnSegment()
            nextSegmentAt += Self.segmentGap
        }

        // Move the road.
        for i in gates.indices {
            gates[i].y += scroll
            gates[i].x += gates[i].slide * dt
            let lo = gates[i].minX, hi = gates[i].maxX
            if gates[i].x < lo { gates[i].x = lo; gates[i].slide = abs(gates[i].slide) }
            if gates[i].x > hi { gates[i].x = hi; gates[i].slide = -abs(gates[i].slide) }
        }
        for i in crates.indices { crates[i].y += scroll }
        for i in enemies.indices {
            switch enemies[i].kind {
            case .boss:
                // Bosses walk in slowly and hold the road ahead of the squad.
                enemies[i].y += scroll * 0.35
                enemies[i].x += (squadX - enemies[i].x) * min(1, dt * 0.4)
            default:
                enemies[i].y += scroll * 1.15
                // Runners close in on the squad sideways once near.
                if enemies[i].y > 40 {
                    let pull = enemies[i].kind == .runner ? 14.0 : 7.0
                    let dx = squadX - enemies[i].x
                    enemies[i].x += max(-pull * dt, min(pull * dt, dx))
                }
            }
        }

        events += fire(dt)
        events += moveBullets(dt)
        events += passGates()
        events += collide()

        gates.removeAll { $0.y > Self.height + 10 }
        crates.removeAll { $0.y > Self.height + 10 }
        enemies.removeAll { $0.y > Self.height + 20 }

        if squad <= 0 {
            squad = 0
            isOver = true
        }
        return events
    }

    private mutating func fire(_ dt: Double) -> [Event] {
        fireTimer += dt
        guard fireTimer >= fireInterval, squad > 0 else { return [] }
        fireTimer = 0
        let n = volleySize
        let each = volleyDamage / Double(n)
        let fan = 4.0 + Double(spreadLevel) * 8
        let across = min(squadRadius, 1.5 * Double(n))
        for k in 0..<n {
            let t = n == 1 ? 0 : Double(k) / Double(n - 1) * 2 - 1
            bullets.append(Bullet(x: squadX + t * across, y: Self.squadY - squadRadius,
                                  dx: t * fan, damage: each))
        }
        return []
    }

    private mutating func moveBullets(_ dt: Double) -> [Event] {
        var events: [Event] = []
        var kept: [Bullet] = []
        kept.reserveCapacity(bullets.count)
        outer: for var b in bullets {
            b.y -= Self.bulletSpeed * dt
            b.x += b.dx * dt
            guard b.y > -10, b.x > -5, b.x < Self.width + 5 else { continue }
            for i in enemies.indices where enemies[i].hp > 0 {
                let e = enemies[i]
                let r = e.kind.radius + 1
                guard abs(b.x - e.x) < r, abs(b.y - e.y) < r else { continue }
                enemies[i].hp -= b.damage
                if enemies[i].hp <= 0 {
                    kills += 1
                    killPoints += e.kind.points
                    if e.kind == .boss { bosses += 1 }
                    events.append(Event(kind: .killed(e.kind), x: e.x, y: e.y))
                }
                continue outer
            }
            for i in crates.indices where crates[i].hp > 0 {
                let c = crates[i]
                guard abs(b.x - c.x) < Crate.halfSize, abs(b.y - c.y) < Crate.halfSize else { continue }
                crates[i].hp -= b.damage
                if crates[i].hp <= 0 {
                    killPoints += 20
                    events.append(open(c))
                }
                continue outer
            }
            kept.append(b)
        }
        enemies.removeAll { $0.hp <= 0 }
        crates.removeAll { $0.hp <= 0 }
        bullets = kept
        return events
    }

    private mutating func open(_ c: Crate) -> Event {
        switch c.reward {
        case .fireRate: fireRateLevel = min(fireRateLevel + 1, Self.maxFireRate)
        case .damage: damageLevel = min(damageLevel + 1, Self.maxDamage)
        case .spread: spreadLevel = min(spreadLevel + 1, Self.maxSpread)
        case .shield: shields += 1
        case .recruits: squad = min(Self.maxSquad, squad + 5)
        }
        return Event(kind: .reward(c.reward), x: c.x, y: c.y)
    }

    private mutating func passGates() -> [Event] {
        var events: [Event] = []
        for i in gates.indices where !gates[i].used && gates[i].y >= Self.squadY {
            gates[i].used = true
            guard abs(gates[i].x - squadX) <= gates[i].halfWidth else { continue }
            squad = min(Self.maxSquad, max(0, gates[i].op.apply(squad)))
            events.append(Event(kind: .gate(gates[i].op), x: gates[i].x, y: gates[i].y))
        }
        return events
    }

    private mutating func collide() -> [Event] {
        var events: [Event] = []
        let reach = squadRadius
        var hit: Set<Int> = []
        for e in enemies where abs(e.y - Self.squadY) < e.kind.radius + reach * 0.6
            && abs(e.x - squadX) < e.kind.radius + reach {
            hit.insert(e.id)
            events.append(take(bite(of: e.kind), at: e.x, e.y, shieldable: e.kind != .boss))
        }
        enemies.removeAll { hit.contains($0.id) }
        var smashed: Set<Int> = []
        for c in crates where abs(c.y - Self.squadY) < Crate.halfSize + reach * 0.6
            && abs(c.x - squadX) < Crate.halfSize + reach {
            smashed.insert(c.id)
            events.append(take(max(1, Int(c.hp / 8)), at: c.x, c.y))
        }
        crates.removeAll { smashed.contains($0.id) }
        return events
    }

    private mutating func take(_ bite: Int, at x: Double, _ y: Double, shieldable: Bool = true) -> Event {
        if shieldable && shields > 0 {
            shields -= 1
            return Event(kind: .shieldBlocked, x: x, y: y)
        }
        let lost = min(squad, bite)
        squad -= lost
        return Event(kind: .lost(lost), x: x, y: y)
    }

    // MARK: - What comes next

    private mutating func newID() -> Int {
        nextID += 1
        return nextID
    }

    private mutating func spawnSegment() {
        segments += 1
        if segments % Self.segmentsPerBoss == 0 {
            spawnBoss()
            return
        }
        // Gates every other segment, otherwise enemies, with Crates mixed in.
        switch segments % 4 {
        case 1: spawnGates()
        case 2: spawnEnemies(); if Bool.random(using: &rng) { spawnCrates(count: 1, y: -45) }
        case 3: spawnEnemies(light: true); spawnCrates(count: Int.random(in: 1...2, using: &rng), y: -30)
        default: spawnGates()
        }
    }

    /// One or two sliding gates: usually a good one and a bad one.
    private mutating func spawnGates() {
        let tier = 1 + segments / 6
        let good = randomOp(good: true, tier: tier)
        let bad = randomOp(good: Double.random(in: 0..<1, using: &rng) < 0.25, tier: tier)
        let speed = Double.random(in: 14...26, using: &rng) * (1 + Double(segments) * 0.02)
        let leftFirst = Bool.random(using: &rng)
        // Each gate slides along its own half, so sometimes there's a gap
        // between them and sometimes they meet in the middle.
        gates.append(Gate(id: newID(), op: leftFirst ? good : bad, y: -8, x: 25,
                          slide: speed, minX: 15, maxX: 35))
        gates.append(Gate(id: newID(), op: leftFirst ? bad : good, y: -8, x: 75,
                          slide: -speed, minX: 65, maxX: 85))
    }

    private mutating func randomOp(good: Bool, tier: Int) -> Op {
        let roll = Double.random(in: 0..<1, using: &rng)
        if good {
            if roll < Self.multiplyChance { return .multiply(2) }
            return .add(Int.random(in: 2...5, using: &rng) + tier / 4)
        }
        if roll < 0.25 { return .divide(2) }
        return .subtract(Int.random(in: 1...3, using: &rng) + tier - 1)
    }

    private mutating func spawnEnemies(light: Bool = false) {
        let scale = hpScale
        let rows = light ? 1 : Int.random(in: 2...3, using: &rng)
        let perRow = Int.random(in: 3...5, using: &rng) + segments / 10
        for r in 0..<rows {
            for k in 0..<min(perRow, 8) {
                let x = 12 + Double(k) * (76 / Double(max(1, min(perRow, 8) - 1)))
                let hp = 1.6 * scale
                enemies.append(Enemy(id: newID(), kind: .runner, x: x + Double.random(in: -3...3, using: &rng),
                                     y: -8 - Double(r) * 9, hp: hp, maxHP: hp))
            }
        }
        if !light && segments >= 5 {
            let count = 1 + segments / 14
            for _ in 0..<min(count, 3) {
                let hp = 14 * scale
                enemies.append(Enemy(id: newID(), kind: .brute, x: Double.random(in: 15...85, using: &rng),
                                     y: -24, hp: hp, maxHP: hp))
            }
        }
    }

    private mutating func spawnCrates(count: Int, y: Double = -10) {
        let slots = [25.0, 50, 75].shuffled(using: &rng)
        for x in slots.prefix(count) {
            let reward = availableRewards.randomElement(using: &rng) ?? .recruits
            crates.append(Crate(id: newID(), reward: reward, x: x, y: y, hp: 6 * hpScale))
        }
    }

    /// Rewards still worth giving: full upgrades drop out.
    private var availableRewards: [Reward] {
        Reward.allCases.filter {
            switch $0 {
            case .fireRate: fireRateLevel < Self.maxFireRate
            case .damage: damageLevel < Self.maxDamage
            case .spread: spreadLevel < Self.maxSpread
            case .shield: shields < 3
            case .recruits: true
            }
        }
    }

    /// Shooters lost to one enemy: more the further the run goes, so big
    /// squads still feel hits. A Boss takes half the squad.
    func bite(of kind: EnemyKind) -> Int {
        guard kind != .boss else { return max(kind.bite, (squad + 1) / 2) }
        return Int(Double(kind.bite) * (1 + Double(segments) * tuning.bite))
    }

    private mutating func spawnBoss() {
        let hp = 100 * hpScale * (1 + Double(bosses) * 0.4)
        enemies.append(Enemy(id: newID(), kind: .boss, x: Self.width / 2, y: -20, hp: hp, maxHP: hp))
    }

    // MARK: - Test setup

    mutating func place(_ gate: Gate) { gates.append(gate) }
    mutating func place(_ enemy: Enemy) { enemies.append(enemy) }
    mutating func place(_ crate: Crate) { crates.append(crate) }
    mutating func setSquadX(_ x: Double) { squadX = x; targetX = x }
}

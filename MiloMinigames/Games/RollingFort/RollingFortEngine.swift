import Foundation

/// Rolling Fort: a fort on wheels rolls right through endless zombies, seen
/// from the side. The Hero on top and the Weapons on the Floors fire on their
/// own. Kills pay coins, which buy Floors, Weapons to put on them and
/// upgrades; Energy builds up over time and pays for a Blast or a Repair.
/// Walkers stop the fort and hit the bottom Floor, flyers go straight for the
/// Hero, and a tall Brute, which comes every 250 m, hits the bottom two
/// storeys at once. A Floor out of health is gone and everything above it
/// drops down. The run ends when the Hero falls. Score is meters rolled.
///
/// The view is `width` units wide and `height` tall, y growing downward,
/// with the fort standing still at the left and the road scrolling past.
/// One unit of road is one meter.
struct RollingFortEngine: Codable, Equatable, Sendable {
    static let width = 100.0
    static let height = 130.0
    static let groundY = 120.0
    static let fortLeft = 4.0
    static let fortRight = 24.0
    static let cartHeight = 6.0
    static let floorHeight = 13.0
    static let maxFloors = 5
    static let maxLevel = 10
    static let rollSpeed = 5.0
    static let bruteEvery = 250.0
    static let floorPrices = [30, 60, 110, 180, 270]
    /// By how many Floors already have a Weapon.
    static let weaponPrices = [30, 60, 100, 160, 240]
    static let energyRates = [0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0]
    static let energyPrices = [40, 80, 140, 220, 320, 450]
    static let maxEnergy = 60.0
    static let blastCost = 30.0
    static let repairCost = 20.0
    /// Flyers start coming after this many meters.
    static let flyersFrom = 150.0

    // MARK: - Weapons

    enum Weapon: String, Codable, CaseIterable, Sendable {
        case rifle, flamer, cannon, rocket

        var name: String { rawValue.capitalized }
        var range: Double {
            switch self {
            case .rifle: 70
            case .flamer: 24
            case .cannon: 85
            case .rocket: 95
            }
        }
        var cooldown: Double {
            switch self {
            case .rifle: 0.45
            case .flamer: 0.15
            case .cannon: 2.0
            case .rocket: 1.4
            }
        }
        var baseDamage: Double {
            switch self {
            case .rifle: 6
            case .flamer: 2.6
            case .cannon: 20
            case .rocket: 13
            }
        }
        /// Radius of the blast where a shot lands.
        var splash: Double {
            switch self {
            case .cannon: 11
            case .rocket: 6
            default: 0
            }
        }
        var shotSpeed: Double {
            switch self {
            case .rifle: 160
            case .flamer: 0
            case .cannon: 70
            case .rocket: 80
            }
        }
        var blurb: String {
            switch self {
            case .rifle: "Fast single shots"
            case .flamer: "Burns everything close in front"
            case .cannon: "Slow, big splash, ground only"
            case .rocket: "Goes for flyers first"
            }
        }
    }

    /// Damage grows by a third of the base each level.
    static func levelScale(_ level: Int) -> Double { 1 + 0.35 * Double(level - 1) }

    /// The price of the next level after `level` (Floors and the Hero).
    static func upgradePrice(_ level: Int) -> Int { Int((25 * pow(1.45, Double(level - 1))).rounded()) }

    // MARK: - Things

    struct Floor: Codable, Equatable, Identifiable, Sendable {
        let id: Int
        /// nil until one is bought for it.
        var weapon: Weapon?
        var level = 1
        var hp: Double
        /// Coins put in so far, for the Sell refund.
        var spent: Int
        var cooldown = 0.0
        /// Seconds since it last fired, for muzzle flashes.
        var sinceShot = 9.0

        var maxHP: Double { RollingFortEngine.floorHP(level: level) }
    }

    static func floorHP(level: Int) -> Double { 90 + 40 * Double(level - 1) }
    static func heroMaxHP(level: Int) -> Double { 100 + 40 * Double(level - 1) }

    enum Kind: String, Codable, Sendable {
        case walker, runner, flyer, brute

        var radius: Double {
            switch self {
            case .walker: 3.5
            case .runner: 3
            case .flyer: 3
            case .brute: 7
            }
        }
        var height: Double {
            switch self {
            case .walker: 9.5
            case .runner: 8
            case .flyer: 6
            case .brute: 26
            }
        }
        /// How many storeys up from the Cart it can hit, all at once.
        var reach: Int { self == .brute ? 2 : 1 }
        var speed: Double {
            switch self {
            case .walker: 4
            case .runner: 9
            case .flyer: 7
            case .brute: 2.5
            }
        }
        var baseHP: Double {
            switch self {
            case .walker: 20
            case .runner: 12
            case .flyer: 14
            case .brute: 170
            }
        }
        /// Damage per bite, about one a second.
        var bite: Double {
            switch self {
            case .walker: 6
            case .runner: 4
            case .flyer: 5
            case .brute: 14
            }
        }
        var coins: Int {
            switch self {
            case .walker: 10
            case .runner: 8
            case .flyer: 12
            case .brute: 120
            }
        }
        var flies: Bool { self == .flyer }
    }

    struct Zombie: Codable, Equatable, Identifiable, Sendable {
        let id: Int
        let kind: Kind
        var x: Double
        var y: Double
        var hp: Double
        let maxHP: Double
        let bite: Double
        var biteCooldown = 0.5
        /// Is biting the fort right now.
        var biting = false
    }

    struct Shot: Codable, Equatable, Identifiable, Sendable {
        let id: Int
        /// nil for the Hero's shots.
        let weapon: Weapon?
        var x: Double
        var y: Double
        let target: Int
        /// Where it's headed: the target, until the target is gone.
        var tx: Double
        var ty: Double
        let damage: Double
        let splash: Double
        let speed: Double
    }

    enum Event: Equatable, Sendable {
        case killed(Kind, x: Double, y: Double, coins: Int)
        case boom(x: Double, y: Double, radius: Double)
        case floorLost(Int)
        case bruteComing
        case blast
        case repaired
    }

    // MARK: - State

    let difficulty: PuzzleDifficulty
    private var rng: SeededGenerator
    private(set) var meters = 0.0
    private(set) var coins = 80
    private(set) var energy = 0.0
    private(set) var energyLevel = 0
    private(set) var heroLevel = 1
    private(set) var heroHP = RollingFortEngine.heroMaxHP(level: 1)
    private var heroCooldown = 0.0
    /// Bottom first, stacked on the Cart.
    private(set) var floors: [Floor] = []
    private(set) var zombies: [Zombie] = []
    private(set) var shots: [Shot] = []
    /// The Weapons on offer for `offerFloor`; play waits for a choice.
    private(set) var offer: [Weapon]?
    private(set) var kills = 0
    private(set) var brutes = 0
    private(set) var isRolling = true
    private var nextID = 1
    private var spawnTimer = 2.0
    private var nextBrute = RollingFortEngine.bruteEvery
    /// The Floor the Weapon on offer is for.
    private(set) var offerFloor: Int?
    private var started = false

    var heroMaxHP: Double { Self.heroMaxHP(level: heroLevel) }
    var score: Int { Int(meters) }
    var isOver: Bool { heroHP <= 0 }
    var isFinished: Bool { isOver }
    var hasStarted: Bool { started }
    var energyRate: Double { Self.energyRates[energyLevel] }
    var floorCount: Int { floors.count }

    init(difficulty: PuzzleDifficulty, seed: UInt64) {
        self.difficulty = difficulty
        rng = SeededGenerator(seed: seed)
    }

    // MARK: - Layout

    /// The top edge of `floors[i]`; -1 gives the Cart's.
    static func floorTop(_ i: Int) -> Double { groundY - cartHeight - Double(i + 1) * floorHeight }
    static func floorMidY(_ i: Int) -> Double { floorTop(i) + floorHeight / 2 }

    static let heroX = 15.0
    /// Where the Hero stands: on the top Floor, or on the Cart when there are none.
    var heroFeetY: Double { Self.floorTop(floors.count - 1) }
    var heroMidY: Double { heroFeetY - 5 }

    // MARK: - Difficulty

    /// How much tougher zombies are at `meters`: steady growth for the first
    /// 500 m, then compounding. Harder difficulties start tougher and grow faster.
    func toughness(at meters: Double) -> Double {
        let (start, growth): (Double, Double) = switch difficulty {
        case .easy: (1.0, 1.0)
        case .medium: (1.2, 1.15)
        case .hard: (1.4, 1.3)
        }
        let stage = meters / 50
        let steady = 1 + 0.12 * growth * min(stage, 10)
        let compound = pow(1 + 0.06 * growth, max(0, stage - 10))
        return start * steady * compound
    }

    private var spawnRate: Double {
        switch difficulty {
        case .easy: 1.0
        case .medium: 1.15
        case .hard: 1.3
        }
    }

    // MARK: - Shop

    var nextFloorPrice: Int? { floorCount < Self.maxFloors ? Self.floorPrices[floorCount] : nil }
    var canBuyFloor: Bool { offer == nil && !isOver && nextFloorPrice.map { coins >= $0 } ?? false }

    /// Stacks a new, unarmed Floor on top.
    mutating func buyFloor() {
        guard canBuyFloor, let price = nextFloorPrice else { return }
        coins -= price
        floors.append(Floor(id: nextID, hp: Self.floorHP(level: 1), spent: price))
        nextID += 1
        started = true
    }

    /// The price of a Weapon for a Floor; nil if it already has one.
    func weaponPrice(floor id: Int) -> Int? {
        guard let f = floors.first(where: { $0.id == id }), f.weapon == nil else { return nil }
        return Self.weaponPrices[floors.count { $0.weapon != nil }]
    }

    func canBuyWeapon(floor id: Int) -> Bool {
        offer == nil && !isOver && weaponPrice(floor: id).map { coins >= $0 } ?? false
    }

    /// Pays for a Weapon and offers three; play waits until one is chosen.
    mutating func buyWeapon(floor id: Int) {
        guard canBuyWeapon(floor: id), let price = weaponPrice(floor: id),
              let i = floors.firstIndex(where: { $0.id == id }) else { return }
        coins -= price
        floors[i].spent += price
        offerFloor = id
        offer = Array(Weapon.allCases.shuffled(using: &rng).prefix(3))
        started = true
    }

    mutating func choose(_ weapon: Weapon) {
        guard let offer, offer.contains(weapon), let i = floors.firstIndex(where: { $0.id == offerFloor }) else { return }
        floors[i].weapon = weapon
        self.offer = nil
        offerFloor = nil
    }

    func upgradePrice(floor id: Int) -> Int? {
        guard let f = floors.first(where: { $0.id == id }), f.level < Self.maxLevel else { return nil }
        return Self.upgradePrice(f.level)
    }

    func canUpgrade(floor id: Int) -> Bool {
        offer == nil && !isOver && upgradePrice(floor: id).map { coins >= $0 } ?? false
    }

    /// Raises a Floor a level: more health now, and more damage from its Weapon.
    mutating func upgrade(floor id: Int) {
        guard canUpgrade(floor: id), let price = upgradePrice(floor: id),
              let i = floors.firstIndex(where: { $0.id == id }) else { return }
        coins -= price
        let before = floors[i].maxHP
        floors[i].level += 1
        floors[i].spent += price
        floors[i].hp += floors[i].maxHP - before
        started = true
    }

    func sellValue(floor id: Int) -> Int? {
        guard let f = floors.first(where: { $0.id == id }) else { return nil }
        return f.spent / 2
    }

    /// Sells a Floor for half what went into it; the Floors above drop down.
    mutating func sell(floor id: Int) {
        guard offer == nil, !isOver, let value = sellValue(floor: id) else { return }
        floors.removeAll { $0.id == id }
        coins += value
        started = true
    }

    var heroUpgradePrice: Int? { heroLevel < Self.maxLevel ? Self.upgradePrice(heroLevel) : nil }
    var canUpgradeHero: Bool { offer == nil && !isOver && heroUpgradePrice.map { coins >= $0 } ?? false }

    /// More damage and health for the Hero.
    mutating func upgradeHero() {
        guard canUpgradeHero, let price = heroUpgradePrice else { return }
        coins -= price
        let before = heroMaxHP
        heroLevel += 1
        heroHP += heroMaxHP - before
        started = true
    }

    var energyUpgradePrice: Int? { energyLevel < Self.energyPrices.count ? Self.energyPrices[energyLevel] : nil }
    var canUpgradeEnergy: Bool { offer == nil && !isOver && energyUpgradePrice.map { coins >= $0 } ?? false }

    mutating func upgradeEnergy() {
        guard canUpgradeEnergy, let price = energyUpgradePrice else { return }
        coins -= price
        energyLevel += 1
        started = true
    }

    // MARK: - Specials

    var canBlast: Bool { offer == nil && !isOver && energy >= Self.blastCost }
    var canRepair: Bool { offer == nil && !isOver && energy >= Self.repairCost && (heroHP < heroMaxHP || floors.contains { $0.hp < $0.maxHP }) }

    /// The damage a Blast does to every zombie on screen.
    var blastDamage: Double { 60 * toughness(at: meters) }

    mutating func blast() -> [Event] {
        guard canBlast else { return [] }
        energy -= Self.blastCost
        started = true
        for i in zombies.indices where zombies[i].x < Self.width + 5 { zombies[i].hp -= blastDamage }
        return [.blast] + reap()
    }

    /// Heals every Floor, and the Hero, by a third of its health.
    mutating func repair() -> [Event] {
        guard canRepair else { return [] }
        energy -= Self.repairCost
        started = true
        for i in floors.indices { floors[i].hp = min(floors[i].maxHP, floors[i].hp + floors[i].maxHP / 3) }
        heroHP = min(heroMaxHP, heroHP + heroMaxHP / 3)
        return [.repaired]
    }

    // MARK: - Clock

    mutating func tick(_ seconds: Double) -> [Event] {
        guard !isOver, offer == nil else { return [] }
        var events: [Event] = []
        var left = seconds
        while left > 0, !isOver {
            let dt = min(left, 0.05)
            left -= dt
            events += step(dt)
        }
        return events
    }

    private mutating func step(_ dt: Double) -> [Event] {
        var events: [Event] = []
        started = true
        energy = min(Self.maxEnergy, energy + energyRate * dt)

        // Roll on unless a walker is in the way.
        isRolling = !zombies.contains { !$0.kind.flies && $0.x - $0.kind.radius <= Self.fortRight + 0.5 }
        let roll = isRolling ? Self.rollSpeed * dt : 0
        meters += roll

        // Spawning.
        spawnTimer -= dt
        if spawnTimer <= 0 {
            spawn()
            spawnTimer = max(0.55, 2.4 - meters / 450) / spawnRate * Double.random(in: 0.7...1.3, using: &rng)
        }
        if meters >= nextBrute {
            nextBrute += Self.bruteEvery
            add(.brute, x: Self.width + 8, y: Self.groundY)
            brutes += 1
            events.append(.bruteComing)
        }

        // Zombies close in and bite.
        for i in zombies.indices {
            var z = zombies[i]
            z.biteCooldown -= dt
            if z.kind.flies {
                let tx = Self.heroX + z.kind.radius + 3, ty = heroMidY
                let dx = tx - z.x, dy = ty - z.y, d = hypot(dx, dy)
                z.biting = d < 1.5
                if !z.biting {
                    let step = min(d, (z.kind.speed + roll / dt * 0.3) * dt)
                    z.x += dx / d * step
                    z.y += dy / d * step
                }
            } else {
                let front = Self.fortRight + z.kind.radius
                z.biting = z.x <= front + 0.5
                if !z.biting { z.x = max(front, z.x - z.kind.speed * dt - roll) }
            }
            if z.biting, z.biteCooldown <= 0 {
                z.biteCooldown = 1
                if z.kind.flies {
                    heroHP -= z.bite
                } else {
                    // The Hero stands one storey above the top Floor.
                    for storey in 0..<z.kind.reach {
                        if storey < floors.count { floors[storey].hp -= z.bite } else if storey == floors.count { heroHP -= z.bite }
                    }
                }
            }
            zombies[i] = z
        }

        // A Floor that falls takes its weapon with it; the ones above drop down.
        var i = floors.count - 1
        while i >= 0 {
            if floors[i].hp <= 0 {
                floors.remove(at: i)
                events.append(.floorLost(i))
            }
            i -= 1
        }
        if isOver { return events }

        // The weapons and the Hero fire.
        for f in floors.indices {
            floors[f].cooldown -= dt
            floors[f].sinceShot += dt
            guard let w = floors[f].weapon, floors[f].cooldown <= 0 else { continue }
            let y = Self.floorMidY(f)
            let damage = w.baseDamage * Self.levelScale(floors[f].level)
            if w == .flamer {
                let hit = zombies.indices.filter { zombies[$0].x - Self.fortRight < w.range && abs(zombies[$0].y - y) < 14 }
                guard !hit.isEmpty else { continue }
                for z in hit { zombies[z].hp -= damage }
            } else {
                guard let target = pickTarget(for: w, from: y) else { continue }
                fire(w, from: Self.fortRight, y, at: target, damage: damage)
            }
            floors[f].cooldown = w.cooldown
            floors[f].sinceShot = 0
        }
        heroCooldown -= dt
        if heroCooldown <= 0, let target = nearest(from: heroMidY, range: 80, where: { _ in true }) {
            fire(nil, from: Self.heroX + 3, heroMidY, at: target, damage: 5 * Self.levelScale(heroLevel))
            heroCooldown = 0.6
        }

        // Shots fly to their targets.
        var landed: [Shot] = []
        for s in shots.indices {
            if let z = zombies.first(where: { $0.id == shots[s].target }) {
                shots[s].tx = z.x
                shots[s].ty = z.y
            }
            let dx = shots[s].tx - shots[s].x, dy = shots[s].ty - shots[s].y, d = hypot(dx, dy)
            let step = shots[s].speed * dt
            if d <= step + 1 {
                landed.append(shots[s])
            } else {
                shots[s].x += dx / d * step
                shots[s].y += dy / d * step
            }
        }
        let landedIDs = Set(landed.map(\.id))
        shots.removeAll { landedIDs.contains($0.id) }
        for s in landed {
            if s.splash > 0 {
                for z in zombies.indices where hypot(zombies[z].x - s.tx, zombies[z].y - s.ty) <= s.splash + zombies[z].kind.radius {
                    // Cannon shells land on the ground and can't reach flyers.
                    if s.weapon == .cannon && zombies[z].kind.flies { continue }
                    zombies[z].hp -= s.damage
                }
                events.append(.boom(x: s.tx, y: s.ty, radius: s.splash))
            } else if let z = zombies.firstIndex(where: { $0.id == s.target }) {
                zombies[z].hp -= s.damage
            }
        }
        events += reap()
        return events
    }

    /// Removes dead zombies and pays for them.
    private mutating func reap() -> [Event] {
        var events: [Event] = []
        for z in zombies where z.hp <= 0 {
            let pay = z.kind.coins
            coins += pay
            kills += 1
            events.append(.killed(z.kind, x: z.x, y: z.y, coins: pay))
        }
        zombies.removeAll { $0.hp <= 0 }
        return events
    }

    private mutating func spawn() {
        let r = Double.random(in: 0..<1, using: &rng)
        let kind: Kind
        if meters >= Self.flyersFrom && r < 0.25 {
            kind = .flyer
        } else if meters >= 50 && r < 0.5 {
            kind = .runner
        } else {
            kind = .walker
        }
        let y = kind.flies ? Double.random(in: 25...70, using: &rng) : Self.groundY
        add(kind, x: Self.width + Double.random(in: 4...10, using: &rng), y: y)
    }

    private mutating func add(_ kind: Kind, x: Double, y: Double) {
        let hp = kind.baseHP * toughness(at: meters)
        let bite = kind.bite * (1 + (toughness(at: meters) - 1) * 0.6)
        zombies.append(Zombie(id: nextID, kind: kind, x: x, y: kind.flies ? y : Self.groundY - kind.height / 2, hp: hp, maxHP: hp, bite: bite))
        nextID += 1
    }

    private func nearest(from y: Double, range: Double, where ok: (Zombie) -> Bool) -> Zombie? {
        zombies.filter { $0.x < Self.width + 2 && ok($0) && hypot($0.x - Self.fortRight, $0.y - y) <= range }
            .min { hypot($0.x - Self.fortRight, $0.y - y) < hypot($1.x - Self.fortRight, $1.y - y) }
    }

    private func pickTarget(for w: Weapon, from y: Double) -> Zombie? {
        switch w {
        case .rocket: nearest(from: y, range: w.range) { $0.kind.flies } ?? nearest(from: y, range: w.range) { _ in true }
        case .cannon: nearest(from: y, range: w.range) { !$0.kind.flies }
        default: nearest(from: y, range: w.range) { _ in true }
        }
    }

    private mutating func fire(_ w: Weapon?, from x: Double, _ y: Double, at z: Zombie, damage: Double) {
        shots.append(Shot(id: nextID, weapon: w, x: x, y: y, target: z.id, tx: z.x, ty: z.y, damage: damage,
                          splash: w?.splash ?? 0, speed: w?.shotSpeed ?? 160))
        nextID += 1
    }

    // MARK: - Tests

    /// Puts a zombie on the road (for tests).
    mutating func place(_ kind: Kind, x: Double, y: Double? = nil, hp: Double? = nil) {
        add(kind, x: x, y: y ?? Self.groundY)
        if let hp, let i = zombies.indices.last { zombies[i].hp = hp }
    }

    /// Hands over coins (for tests).
    mutating func grant(coins n: Int) { coins += n }

    /// Fills Energy (for tests).
    mutating func grant(energy n: Double) { energy = min(Self.maxEnergy, energy + n) }
}

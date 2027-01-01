import Foundation

/// The rules behind the hero defense Minigames, Bow Rider and Ice Survive. A
/// Hero moves around an open field with the Base in the middle. Waves of
/// enemies walk in to tear the Base down; the Hero fights them, gathers
/// resources, and spends them at Pads. The Base itself grows, and each step
/// opens more Plots to build on. The run ends when the Base falls; the score
/// is the number of waves survived, and every run pays a currency for
/// permanent upgrades.
///
/// - Bow Rider: a mounted archer. Enemies drop gold, picked up on touch. The
///   Base grows from a camp to a citadel. Gold also clears the fog from the
///   four Lands around home, each with a gold mine and an archer camp, and
///   each one more way in for the enemy.
/// - Ice Survive: an ax hero. Trees give wood and animals drop meat, carried
///   in a limited Stack that has to be walked home. The Base is a Furnace
///   that keeps a circle warm; upgrading it widens the circle. Buildings only
///   work in the warmth, staffed by survivors rescued from the snow. At night
///   the wave comes, and the Furnace burns wood: when it runs out, the circle
///   shrinks.
///
/// Positions are in field units, y growing downward.
struct HeroDefenseEngine: RunEngine, Equatable {
    static let padRadius = 5.5
    static let maxLevel = 10
    /// Seconds a Pad rests after a level is bought before it takes more.
    static let padRest = 0.75
    static let heroRespawn = 5.0
    /// Seconds over which a wave's enemies arrive.
    static let waveSpread = 10.0
    /// Wood a full tree holds, and seconds a felled one takes to grow back.
    static let treeWood = 5
    static let treeRegrow = 45.0
    /// Bow Rider's home land, half its size, and how deep each Land around it is.
    static let homeHalfWidth = 76.0
    static let homeHalfHeight = 96.0
    static let landDepthX = 72.0
    static let landDepthY = 82.0

    /// Which Minigame these rules are playing.
    enum Variant: String, Codable, Sendable {
        case bowRider, iceSurvive

        /// What the Base is called at each of its levels.
        var baseNames: [String] {
            switch self {
            case .bowRider: ["Camp", "Outpost", "Fort", "Castle", "Citadel"]
            case .iceSurvive: ["Campfire", "Stove", "Furnace", "Great Furnace", "Blast Furnace", "Heart of Fire"]
            }
        }
    }

    enum Resource: String, Codable, CaseIterable, Sendable {
        case gold, wood, meat
    }

    // MARK: - Permanent upgrades

    /// What Renown (Bow Rider) or Embers (Ice Survive) buy, for every run from
    /// then on. Together they make a run about twice as strong.
    static func upgrades(_ v: Variant) -> [PermanentUpgrade] {
        switch v {
        case .bowRider: [
            PermanentUpgrade(id: "hero", title: "Bow Practice", iconSystemName: "figure.archery", costs: [20, 35, 60, 95, 145]) { "+\($0 * 10)% hero damage" },
            PermanentUpgrade(id: "horse", title: "Fine Horse", iconSystemName: "figure.equestrian.sports", costs: [10, 25, 45, 75, 115]) { "+\($0 * 4)% speed, +\($0 * 10)% hero health" },
            PermanentUpgrade(id: "weapons", title: "Fletchers", iconSystemName: "scope", costs: [20, 40, 70, 110, 170]) { "+\($0 * 8)% damage from the base and camps" },
            PermanentUpgrade(id: "base", title: "Masons", iconSystemName: "building.columns.fill", costs: [15, 30, 55, 90, 140]) { "+\($0 * 10)% base health" },
            PermanentUpgrade(id: "start", title: "War Chest", iconSystemName: "shippingbox.fill", costs: [10, 20, 35, 60, 95]) { "Start with \($0 * 30) gold" },
            PermanentUpgrade(id: "income", title: "Good Trade", iconSystemName: "dollarsign.circle.fill", costs: [20, 40, 70, 110, 170]) { "+\($0 * 5)% gold from everything" },
        ]
        case .iceSurvive: [
            PermanentUpgrade(id: "hero", title: "Sharp Ax", iconSystemName: "hammer.fill", costs: [20, 35, 60, 95, 145]) { "+\($0 * 10)% ax damage, +\($0 * 5)% chopping" },
            PermanentUpgrade(id: "horse", title: "Warm Furs", iconSystemName: "figure.walk", costs: [10, 25, 45, 75, 115]) { "+\($0 * 12)% hero health, less hurt by cold" },
            PermanentUpgrade(id: "weapons", title: "Long Spears", iconSystemName: "scope", costs: [20, 40, 70, 110, 170]) { "+\($0 * 10)% watchtower damage" },
            PermanentUpgrade(id: "base", title: "Firebricks", iconSystemName: "flame.fill", costs: [15, 30, 55, 90, 140]) { "+\($0 * 10)% furnace health, -\($0 * 6)% wood burned" },
            PermanentUpgrade(id: "start", title: "Supplies", iconSystemName: "shippingbox.fill", costs: [10, 20, 35, 60, 95]) { "Start with \($0 * 10) wood and \($0 * 4) meat" },
            PermanentUpgrade(id: "income", title: "Strong Backs", iconSystemName: "person.2.fill", costs: [20, 40, 70, 110, 170]) { "+\($0 * 8)% from workers, carry \($0) more" },
        ]
        }
    }

    /// The levels owned when the run began.
    let perks: [String: Int]
    private func perk(_ id: String, _ each: Double) -> Double { 1 + each * Double(perks[id] ?? 0) }

    struct Price: Equatable, Sendable {
        let resource: Resource
        let amount: Int
    }

    // MARK: - Pads

    /// Something to upgrade or build at a Pad.
    enum Upgrade: String, Codable, CaseIterable, Sendable {
        /// The Base itself, in both games.
        case base
        /// The Hero's weapon, health and speed.
        case hero
        // Bow Rider.
        /// Archers on the Base shoot the nearest enemy in range.
        case archers
        /// More Base health, and repairs it.
        case walls
        /// Throws stones that hit everything near where they land.
        case catapult
        /// Slows enemies near the Base.
        case frost
        /// Shoots far, at the toughest enemy in range.
        case ballista
        /// Clears the fog from a Land.
        case land
        /// A Land's gold mine: pays by itself.
        case mine
        /// A Land's archers.
        case camp
        // Ice Survive.
        /// A Watchtower with a spear thrower.
        case tower
        /// Workers cut wood.
        case sawmill
        /// Workers bring meat.
        case hut
        /// Room for more survivors.
        case shelter
        /// Mends the Base and every Barricade.
        case repair
        /// A wooden wall that enemies stop to break.
        case barricade
    }

    struct Pad: Codable, Equatable, Sendable {
        var upgrade: Upgrade
        var x: Double
        var y: Double
        var level: Int
        /// Put toward the next level, in the Pad's resource.
        var paid = 0
        /// The Base level this Plot needs before it can be built on.
        var unlockAt = 0
        /// The Land this Pad clears or stands in (Bow Rider).
        var side: Side?
        /// A Barricade's health.
        var hp = 0.0
        /// Seconds until it shoots again.
        var cooldown = 0.0
        /// Seconds until the Pad takes resources again after a level-up.
        var rest = 0.0
        /// Seconds of its latest shot, for drawing.
        var sinceShot = 9.0
        /// Part of a resource made so far, by a mine or workers.
        var made = 0.0
    }

    /// The Lands around home in Bow Rider.
    enum Side: Int, Codable, CaseIterable, Sendable {
        case north, east, south, west

        var name: String {
            switch self {
            case .north: "Pine Hills"
            case .east: "Old Quarry"
            case .south: "River Meadow"
            case .west: "Lost Ruins"
            }
        }
        /// Which way it lies from home.
        var direction: (x: Double, y: Double) {
            switch self {
            case .north: (0, -1)
            case .east: (1, 0)
            case .south: (0, 1)
            case .west: (-1, 0)
            }
        }
    }

    /// A survivor, out in the snow or at work in the warmth (Ice Survive).
    struct Survivor: Codable, Equatable, Sendable {
        enum State: String, Codable, Sendable { case lost, following, home }
        var id: Int
        var x: Double
        var y: Double
        var state = State.lost
        /// The index of the Pad it works at.
        var job: Int?
    }

    // MARK: - Enemies

    enum EnemyKind: String, Codable, CaseIterable, Sendable {
        case raider, runner, brute, bowman, warlord
        case wolf, bear, greatBear

        var radius: Double {
            switch self {
            case .raider: 2.6
            case .runner: 2.1
            case .brute: 4.2
            case .bowman: 2.4
            case .warlord: 6.5
            case .wolf: 2.3
            case .bear: 4.0
            case .greatBear: 6.5
            }
        }

        var baseHP: Double {
            switch self {
            case .raider: 14
            case .runner: 8
            case .brute: 60
            case .bowman: 16
            case .warlord: 260
            case .wolf: 11
            case .bear: 55
            case .greatBear: 260
            }
        }

        /// Units a second.
        var speed: Double {
            switch self {
            case .raider: 11
            case .runner: 20
            case .brute: 7.5
            case .bowman: 11
            case .warlord: 6.5
            case .wolf: 15
            case .bear: 8
            case .greatBear: 6.5
            }
        }

        /// Damage a second while attacking.
        var dps: Double {
            switch self {
            case .raider: 3
            case .runner: 2.5
            case .brute: 8
            case .bowman: 4
            case .warlord: 12
            case .wolf: 4
            case .bear: 9
            case .greatBear: 12
            }
        }

        /// What it drops: gold for Bow Rider's enemies, meat for animals.
        var bounty: Int {
            switch self {
            case .raider: 4
            case .runner: 3
            case .brute: 14
            case .bowman: 6
            case .warlord: 80
            case .wolf: 2
            case .bear: 5
            case .greatBear: 15
            }
        }

        /// How far it attacks from: only a Bowman keeps its distance.
        var range: Double { self == .bowman ? 24 : 0 }

        var drop: Resource {
            switch self {
            case .raider, .runner, .brute, .bowman, .warlord: .gold
            case .wolf, .bear, .greatBear: .meat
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
        /// Seconds until a Bowman shoots again.
        var cooldown = 1.0
        /// Seconds of frost left on it.
        var chilled = 0.0
        /// Part of the wave under way, so it must fall before the wave ends.
        /// Daytime wanderers aren't.
        var inWave = true
    }

    /// Something to pick up.
    struct Pickup: Codable, Equatable, Sendable {
        var id: Int
        var x: Double
        var y: Double
        var value: Int
        var resource: Resource = .gold
    }

    /// A tree to chop for wood (Ice Survive).
    struct Tree: Codable, Equatable, Sendable {
        var x: Double
        var y: Double
        var wood = HeroDefenseEngine.treeWood
        /// Seconds until a felled tree is back.
        var regrowIn = 0.0
    }

    struct Projectile: Codable, Equatable, Sendable {
        enum Kind: String, Codable, Sendable { case arrow, towerArrow, stone, spear, bolt, enemyArrow }
        var kind: Kind
        var x: Double
        var y: Double
        /// Arrows chase an enemy; stones fly to a spot.
        var targetID: Int?
        var tx: Double
        var ty: Double
        var damage: Double
    }

    /// Something that just happened, for the view.
    enum Event: Equatable, Sendable {
        case levelUp(Upgrade, Int)
        case cleared(Side)
        case earned(Resource, Int, x: Double, y: Double)
        case rescued(Int)
        case noRoom
        case fireOut
        case repaired
        case waveStarted(Int)
        case waveCleared(Int)
        case heroDown
        case baseHit
        case banked(wood: Int, meat: Int)
        case stackFull
        case splash(x: Double, y: Double)
    }

    /// An enemy of this wave still to walk in, and seconds until it does.
    private struct Incoming: Codable, Equatable, Sendable {
        var kind: EnemyKind
        var at: Double
    }

    // MARK: - State

    let variant: Variant
    private(set) var heroX: Double
    private(set) var heroY: Double
    /// Which way the Hero faces, in radians.
    private(set) var heroFacing = -Double.pi / 2
    private(set) var heroHP: Double
    /// Seconds until a downed Hero is back; 0 while up.
    private(set) var respawnIn = 0.0
    private(set) var baseHP: Double
    /// Resources ready to spend.
    private(set) var gold = 0
    private(set) var wood = 0
    private(set) var meat = 0
    /// What the Hero carries home (Ice Survive).
    private(set) var carriedWood = 0
    private(set) var carriedMeat = 0
    private(set) var pads: [Pad]
    private(set) var trees: [Tree] = []
    private(set) var enemies: [Enemy] = []
    private(set) var pickups: [Pickup] = []
    private(set) var survivors: [Survivor] = []
    /// How much of its circle the Furnace keeps warm, 0.4 to 1.
    private(set) var heat = 1.0
    /// The Furnace ran out of wood, and isn't back to full warmth yet.
    private(set) var isFireOut = false
    private(set) var projectiles: [Projectile] = []
    /// The wave under way, or the last one if between waves.
    private(set) var wave = 0
    /// Waves fully beaten.
    private(set) var wavesSurvived = 0
    private(set) var kills = 0
    /// Repairs bought so far: each costs more than the last (Ice Survive).
    private(set) var repairs = 0
    /// Seconds until the next wave, while between waves.
    private(set) var nextWaveIn: Double
    private(set) var isOver = false
    private(set) var elapsed = 0.0
    /// The Hero swung at something on the last step, for drawing the ax.
    private(set) var swingTimer = 0.0
    private var incoming: [Incoming] = []
    private var moveX = 0.0
    private var moveY = 0.0
    private var heroCooldown = 0.0
    private var burned = 0.0
    private var sinceNoRoom = 9.0
    private var dayWanderer = 0.0
    private var nextID = 0
    private var rng: SeededGenerator

    init(variant: Variant = .bowRider, perks: [String: Int] = [:], seed: UInt64 = .random(in: .min ... .max)) {
        self.variant = variant
        self.perks = perks
        rng = SeededGenerator(seed: seed)
        pads = Self.startingPads(variant)
        nextWaveIn = variant == .bowRider ? 8 : 50
        heroX = Self.width(variant) / 2
        heroY = Self.height(variant) / 2 + 20
        heroHP = 0
        baseHP = 0
        heroHP = heroMaxHP
        baseHP = baseMaxHP
        let supplies = perks["start"] ?? 0
        switch variant {
        case .bowRider: gold = 30 * supplies
        case .iceSurvive:
            wood = 10 * supplies
            meat = 4 * supplies
            trees = Self.plantTrees(&rng)
            dayWanderer = 12
            survivors = [Survivor(id: -1, x: baseX - 12, y: baseY - 14, state: .home)]
            assignJobs()
            strand()
        }
    }

    func restarted() -> Self { Self(variant: variant, perks: perks) }

    /// What the run pays for permanent upgrades.
    var reward: Int { wavesSurvived * (wavesSurvived + 11) / 2 }

    // MARK: - The field

    static func width(_ v: Variant) -> Double { v == .bowRider ? (homeHalfWidth + landDepthX) * 2 : 190 }
    static func height(_ v: Variant) -> Double { v == .bowRider ? (homeHalfHeight + landDepthY) * 2 : 250 }
    var width: Double { Self.width(variant) }
    var height: Double { Self.height(variant) }
    var baseX: Double { width / 2 }
    var baseY: Double { height / 2 }
    /// Enemies stop here to attack. It widens as the Base grows.
    var baseRadius: Double {
        let l = level(.base) - 1
        return variant == .bowRider ? [9, 11, 13, 15.5, 18][l] : 8 + 0.5 * Double(l)
    }
    /// Inside this the Hero heals fast and, in Ice Survive, banks its Stack.
    var homeRadius: Double { variant == .bowRider ? baseRadius + 11 : 22 }

    /// A rectangle of field the Hero can walk in.
    struct Area: Equatable, Sendable {
        let minX, minY, maxX, maxY: Double
        func contains(_ x: Double, _ y: Double) -> Bool { x >= minX && x <= maxX && y >= minY && y <= maxY }
    }

    /// Home, without the Lands.
    var home: Area {
        variant == .bowRider
            ? Area(minX: baseX - Self.homeHalfWidth, minY: baseY - Self.homeHalfHeight, maxX: baseX + Self.homeHalfWidth, maxY: baseY + Self.homeHalfHeight)
            : Area(minX: 0, minY: 0, maxX: width, maxY: height)
    }
    func area(_ side: Side) -> Area {
        let h = home
        return switch side {
        case .north: Area(minX: h.minX, minY: 0, maxX: h.maxX, maxY: h.minY)
        case .east: Area(minX: h.maxX, minY: h.minY, maxX: width, maxY: h.maxY)
        case .south: Area(minX: h.minX, minY: h.maxY, maxX: h.maxX, maxY: height)
        case .west: Area(minX: 0, minY: h.minY, maxX: h.minX, maxY: h.maxY)
        }
    }
    func isOpen(_ side: Side) -> Bool { pads.contains { $0.upgrade == .land && $0.side == side && $0.level > 0 } }
    var openLands: Int { pads.count { $0.upgrade == .land && $0.level > 0 } }
    /// Where enemies come in: always north and south, and every open Land.
    var entrances: [Side] { Side.allCases.filter { $0 == .north || $0 == .south || isOpen($0) } }

    /// The nearest spot to (x, y) that the Hero can stand on.
    private func clamped(_ x: Double, _ y: Double) -> (Double, Double) {
        let edge = 3.0
        var areas = [home]
        // An open Land reaches a little into home, so the border is open.
        for side in Side.allCases where variant == .bowRider && isOpen(side) {
            let a = area(side), d = side.direction, reach = 2 * edge
            areas.append(Area(minX: a.minX - (d.x > 0 ? reach : 0), minY: a.minY - (d.y > 0 ? reach : 0),
                              maxX: a.maxX + (d.x < 0 ? reach : 0), maxY: a.maxY + (d.y < 0 ? reach : 0)))
        }
        let spots = areas.map { (min($0.maxX - edge, max($0.minX + edge, x)), min($0.maxY - edge, max($0.minY + edge, y))) }
        return spots.min { hypot($0.0 - x, $0.1 - y) < hypot($1.0 - x, $1.1 - y) }!
    }

    /// Seconds between waves: a short break in Bow Rider, a day in Ice Survive.
    var waveBreak: Double { variant == .bowRider ? 10 : 36 }

    static func startingPads(_ v: Variant) -> [Pad] {
        let baseX = width(v) / 2, baseY = height(v) / 2
        func at(_ u: Upgrade, _ deg: Double, ring: Double, level: Int = 0, unlockAt: Int = 0) -> Pad {
            let a = deg * .pi / 180
            return Pad(upgrade: u, x: baseX + cos(a) * ring, y: baseY + sin(a) * ring, level: level, unlockAt: unlockAt)
        }
        switch v {
        case .bowRider:
            // The Archers and Walls start at level 1, so the Base isn't defenseless.
            var pads = [
                at(.archers, -90, ring: 32, level: 1), at(.catapult, -45, ring: 32, unlockAt: 2), at(.walls, 0, ring: 32, level: 1),
                at(.frost, 45, ring: 32, unlockAt: 3), at(.base, 90, ring: 32, level: 1), at(.ballista, 135, ring: 32, unlockAt: 4),
                at(.hero, 180, ring: 32), at(.catapult, 225, ring: 32, unlockAt: 5),
            ]
            for side in Side.allCases {
                let d = side.direction
                let edge = d.x != 0 ? homeHalfWidth : homeHalfHeight, depth = d.x != 0 ? landDepthX : landDepthY
                pads.append(Pad(upgrade: .land, x: baseX + d.x * (edge - 12), y: baseY + d.y * (edge - 12), level: 0, unlockAt: 2, side: side))
                pads.append(Pad(upgrade: .mine, x: baseX + d.x * (edge + depth * 0.5) - d.y * 24, y: baseY + d.y * (edge + depth * 0.5) + d.x * 24, level: 0, side: side))
                pads.append(Pad(upgrade: .camp, x: baseX + d.x * (edge + depth * 0.4) + d.y * 22, y: baseY + d.y * (edge + depth * 0.4) - d.x * 22, level: 0, side: side))
            }
            return pads
        case .iceSurvive:
            var pads = [
                at(.base, 90, ring: 24, level: 1), at(.hero, 150, ring: 24), at(.repair, 30, ring: 24),
                at(.tower, -90, ring: 26, level: 1), at(.sawmill, -30, ring: 26), at(.hut, 210, ring: 26, unlockAt: 2),
                at(.shelter, 180, ring: 41, unlockAt: 2), at(.tower, 60, ring: 41, unlockAt: 2),
                at(.tower, 120, ring: 41, unlockAt: 3), at(.sawmill, -60, ring: 41, unlockAt: 3),
                at(.hut, 240, ring: 41, unlockAt: 4), at(.tower, 0, ring: 41, unlockAt: 4),
            ]
            // Walls stand further out, toward the cold.
            for (k, deg) in [-90.0, 90, 0, 180, -45, 135, 45, 225].enumerated() {
                pads.append(at(.barricade, deg, ring: 56, unlockAt: k / 2 + 1))
            }
            return pads
        }
    }

    /// Trees around the field, away from the Base and its Plots.
    static func plantTrees(_ rng: inout SeededGenerator) -> [Tree] {
        let w = width(.iceSurvive), h = height(.iceSurvive)
        var trees: [Tree] = []
        var tries = 0
        while trees.count < 40, tries < 3000 {
            tries += 1
            let x = Double.random(in: 8...(w - 8), using: &rng), y = Double.random(in: 8...(h - 8), using: &rng)
            guard hypot(x - w / 2, y - h / 2) > 65, trees.allSatisfy({ hypot($0.x - x, $0.y - y) > 11 }) else { continue }
            trees.append(Tree(x: x, y: y))
        }
        return trees
    }

    var isFinished: Bool { isOver }
    var hasStarted: Bool { elapsed > 0 }
    var score: Int { wavesSurvived }
    var isHeroUp: Bool { respawnIn <= 0 }
    var isBetweenWaves: Bool { incoming.isEmpty && !enemies.contains { $0.inWave } }
    /// Ice Survive's nights are its waves.
    var isNight: Bool { variant == .iceSurvive && !isBetweenWaves }
    var carried: Int { carriedWood + carriedMeat }

    func level(_ u: Upgrade) -> Int { pads.first { $0.upgrade == u }?.level ?? 0 }
    func pad(_ u: Upgrade) -> Pad? { pads.first { $0.upgrade == u } }
    func banked(_ r: Resource) -> Int {
        switch r {
        case .gold: gold
        case .wood: wood
        case .meat: meat
        }
    }

    // MARK: - Tuning

    var heroLevel: Int { level(.hero) }
    var heroMaxHP: Double { (60 + 18 * Double(heroLevel)) * perk("horse", variant == .bowRider ? 0.1 : 0.12) }
    var heroSpeed: Double {
        variant == .bowRider ? (46 + 3.5 * Double(heroLevel)) * perk("horse", 0.04) : 36 + 2.5 * Double(heroLevel)
    }
    var heroRange: Double { variant == .bowRider ? 40 + 2 * Double(heroLevel) : 4.5 }
    var heroDamage: Double { (variant == .bowRider ? 6 : 9) * (1 + 0.35 * Double(heroLevel)) * perk("hero", 0.1) }
    var heroInterval: Double { 0.55 * pow(0.92, Double(heroLevel)) }
    /// How many enemies one shot or swing hits: one more at levels 4 and 8.
    var heroTargets: Int { 1 + (heroLevel >= 4 ? 1 : 0) + (heroLevel >= 8 ? 1 : 0) }
    /// Seconds per chop of a tree.
    var chopInterval: Double { 0.5 * pow(0.9, Double(heroLevel)) / perk("hero", 0.05) }
    /// How much the Hero can carry: grows with the Base.
    var stackSize: Int { [10, 15, 20, 28, 38, 50][min(5, max(0, level(.base) - 1))] + (perks["income"] ?? 0) }
    var baseMaxHP: Double {
        let l = Double(level(.base) - 1)
        return (variant == .bowRider ? 220 + 130 * l + 80 * Double(level(.walls)) : 170 + 130 * l) * perk("base", 0.1)
    }

    /// How far a level raises what a weapon or worker does.
    private func growth(_ level: Int, _ each: Double) -> Double { 1 + each * Double(level - 1) }

    // MARK: - Warmth (Ice Survive)

    /// How far the Furnace keeps the cold away.
    var warmth: Double { [34, 46, 52, 58, 64, 70][min(5, level(.base) - 1)] * heat }
    func isWarm(_ x: Double, _ y: Double) -> Bool { variant == .bowRider || hypot(x - baseX, y - baseY) <= warmth }
    /// Wood the Furnace burns each second of the night.
    var burnRate: Double { (0.16 + 0.1 * Double(level(.base))) * (1 - 0.06 * Double(perks["base"] ?? 0)) }
    /// How many survivors can live here.
    var room: Int { 2 + 2 * level(.shelter) }
    /// Survivors living here or on their way home.
    var population: Int { survivors.count { $0.state != .lost } }
    /// How many workers this Pad has places for.
    func jobs(_ pad: Pad) -> Int {
        guard pad.level > 0 else { return 0 }
        return switch pad.upgrade {
        case .tower: 1
        case .sawmill, .hut: min(3, (pad.level + 2) / 2)
        default: 0
        }
    }
    func workers(at i: Int) -> Int { survivors.count { $0.state == .home && $0.job == i } }
    /// Workers stop when the cold reaches them.
    func isWorking(_ i: Int) -> Bool { workers(at: i) > 0 && isWarm(pads[i].x, pads[i].y) }
    /// What one worker makes each second.
    func output(_ pad: Pad) -> Double { (pad.upgrade == .sawmill ? 0.2 : 0.045) * growth(pad.level, 0.3) * perk("income", 0.08) }
    /// Gold a mine pays each second (Bow Rider).
    func mineRate(_ level: Int) -> Double { 0.7 * growth(level, 0.55) * perk("income", 0.05) }

    func barricadeMaxHP(_ level: Int) -> Double { 70 * Double(level) }

    static func maxLevel(_ u: Upgrade, _ v: Variant) -> Int {
        switch u {
        case .base: v.baseNames.count
        case .shelter: 5
        case .land: 1
        default: maxLevel
        }
    }
    /// As far as this Pad can go with the Base as it is.
    func levelCap(_ pad: Pad) -> Int {
        let most = Self.maxLevel(pad.upgrade, variant)
        return pad.upgrade == .base || pad.upgrade == .land || pad.upgrade == .repair ? most : min(most, 2 * level(.base) + 1)
    }

    /// The Base level a Plot waits for, or nil if it's open now.
    func lockedUntil(_ pad: Pad) -> Int? {
        let base = level(.base)
        // Each Base level past the first lets one more Land be cleared.
        if pad.upgrade == .land, pad.level == 0, openLands >= base - 1 { return openLands + 2 }
        if pad.unlockAt > base { return pad.unlockAt }
        if pad.level >= levelCap(pad), pad.level < Self.maxLevel(pad.upgrade, variant) { return base + 1 }
        return nil
    }

    /// Whether there's anything at this Pad yet: what's in a Land stays
    /// hidden until its fog clears, and the fog's own Pad goes with it.
    func isShown(_ pad: Pad) -> Bool {
        guard let side = pad.side else { return true }
        return pad.upgrade == .land ? pad.level == 0 : isOpen(side)
    }

    /// What the next level of this Pad costs, or nil at the top (or if it
    /// isn't open yet).
    func price(_ pad: Pad) -> Price? {
        guard pad.level < Self.maxLevel(pad.upgrade, variant), lockedUntil(pad) == nil, isShown(pad) else { return nil }
        let l = Double(pad.level)
        // Each of the first 6 levels costs 1.65x the last; levels 7-10, 1.45x.
        func grow(_ start: Double) -> Int {
            Int((start * pow(1.65, min(l, 5)) * pow(1.45, max(0, l - 5))).rounded())
        }
        switch pad.upgrade {
        case .base:
            return variant == .bowRider ? Price(resource: .gold, amount: [70, 190, 450, 1000][pad.level - 1])
                : Price(resource: .wood, amount: [30, 65, 130, 240, 420][pad.level - 1])
        case .hero: return variant == .bowRider ? Price(resource: .gold, amount: grow(25)) : Price(resource: .meat, amount: grow(7))
        case .archers: return Price(resource: .gold, amount: grow(20))
        case .walls: return Price(resource: .gold, amount: grow(22))
        case .catapult: return Price(resource: .gold, amount: grow(35))
        case .frost: return Price(resource: .gold, amount: grow(30))
        case .ballista: return Price(resource: .gold, amount: grow(45))
        case .land: return Price(resource: .gold, amount: [60, 140, 300, 600][openLands])
        case .mine: return Price(resource: .gold, amount: grow(40))
        case .camp: return Price(resource: .gold, amount: grow(22))
        case .tower: return Price(resource: .wood, amount: grow(12))
        case .sawmill: return Price(resource: .wood, amount: grow(15))
        case .hut: return Price(resource: .wood, amount: grow(20))
        case .shelter: return Price(resource: .wood, amount: grow(20))
        case .barricade: return Price(resource: .wood, amount: grow(8))
        case .repair: return Price(resource: .meat, amount: 6 + 3 * repairs)
        }
    }

    /// The price of the first Pad of this kind, in its resource.
    func cost(_ u: Upgrade) -> Int? { pad(u).flatMap(price)?.amount }

    /// Per-game growth: health gains `hpLinear` a wave up to wave
    /// `HeroDefenseEngine.hpKnee`, then compounds by `hpCompound` a wave;
    /// damage gains `dpsLinear` a wave throughout.
    private var hpLinear: Double { variant == .bowRider ? 0.12 : 0.18 }
    private var hpCompound: Double { variant == .bowRider ? 0.15 : 0.16 }
    private var dpsLinear: Double { 0.08 }
    static let hpKnee = 10

    /// Enemy health against wave `n`'s, as a multiple of each kind's base.
    func hpScale(wave n: Int) -> Double {
        let w = max(1, n)
        let early = 1 + hpLinear * Double(min(w, Self.hpKnee) - 1)
        return early * pow(1 + hpCompound, Double(max(0, w - Self.hpKnee)))
    }

    private var hpScale: Double { hpScale(wave: wave) }

    /// Enemy damage in wave `n`, as a multiple of each kind's base.
    func dpsScale(wave n: Int) -> Double { 1 + dpsLinear * Double(max(1, n) - 1) }

    private var dpsScale: Double { dpsScale(wave: wave) }

    /// What a fallen enemy drops in wave `n`: a little more each wave.
    func bounty(_ kind: EnemyKind, wave n: Int) -> Int {
        Int((Double(kind.bounty) * (1 + 0.04 * Double(max(1, n) - 1))).rounded())
    }

    /// Gold for beating wave `n` in Bow Rider, paid straight into the purse.
    func waveBonus(_ n: Int) -> Int { 5 + 2 * n }

    /// Which enemies wave `n` sends.
    func roster(wave n: Int) -> [EnemyKind] {
        // Every open Land brings a few more.
        func count(_ x: Double) -> Int { Int((x * (1 + 0.08 * Double(openLands))).rounded()) }
        var kinds: [EnemyKind] = []
        switch variant {
        case .bowRider:
            kinds += Array(repeating: .raider, count: count(3 + 1.8 * Double(n)))
            if n >= 3 { kinds += Array(repeating: .runner, count: count(Double(n))) }
            if n >= 4 { kinds += Array(repeating: .brute, count: count(Double(n / 3))) }
            if n >= 6 { kinds += Array(repeating: .bowman, count: count(Double(n - 2) / 3)) }
            if n % 5 == 0 { kinds.append(.warlord) }
        case .iceSurvive:
            kinds += Array(repeating: .wolf, count: count(Double(4 + 2 * n)))
            if n >= 2 { kinds += Array(repeating: .bear, count: count(Double(n) / 2)) }
            if n % 5 == 0 { kinds.append(.greatBear) }
        }
        return kinds
    }

    // MARK: - Input

    /// Steers the Hero: (dx, dy) of length up to 1, (0, 0) to stand still.
    mutating func move(dx: Double, dy: Double) {
        let len = hypot(dx, dy)
        if len > 1 {
            moveX = dx / len
            moveY = dy / len
        } else {
            moveX = dx
            moveY = dy
        }
    }

    // MARK: - Time

    @discardableResult
    mutating func tick(_ seconds: Double) -> [Event] {
        guard !isOver, seconds > 0 else { return [] }
        var events: [Event] = []
        var left = min(seconds, 0.25)
        while left > 0 {
            let dt = min(left, 1.0 / 30)
            left -= dt
            events += step(dt)
            if isOver { break }
        }
        return events
    }

    private mutating func step(_ dt: Double) -> [Event] {
        var events: [Event] = []
        elapsed += dt
        swingTimer = max(0, swingTimer - dt)
        events += runWaves(dt)
        moveHero(dt)
        if variant == .iceSurvive {
            events += burn(dt)
            events += moveSurvivors(dt)
        }
        events += bank()
        events += fund(dt)
        moveEnemies(dt)
        events += attack(dt)
        events += heroFights(dt)
        defend(dt)
        events += produce(dt)
        events += moveProjectiles(dt)
        events += collect()
        growTrees(dt)
        if baseHP <= 0 {
            baseHP = 0
            isOver = true
        }
        return events
    }

    private mutating func runWaves(_ dt: Double) -> [Event] {
        var events: [Event] = []
        if isBetweenWaves {
            if wave > wavesSurvived {
                wavesSurvived = wave
                if variant == .bowRider { gold += waveBonus(wave) } else { strand() }
                nextWaveIn = waveBreak
                events.append(.waveCleared(wave))
            }
            nextWaveIn -= dt
            if variant == .iceSurvive { wanderIn(dt) }
            if nextWaveIn <= 0 {
                wave += 1
                let kinds = roster(wave: wave).shuffled(using: &rng)
                incoming = kinds.enumerated().map { i, k in
                    Incoming(kind: k, at: Double(i) / Double(max(1, kinds.count)) * Self.waveSpread)
                }
                events.append(.waveStarted(wave))
            }
            return events
        }
        for i in incoming.indices { incoming[i].at -= dt }
        while let next = incoming.first, next.at <= 0 {
            incoming.removeFirst()
            spawn(next.kind, inWave: true)
        }
        return events
    }

    /// In the day, a lone wolf wanders in now and then; more as nights pass.
    private mutating func wanderIn(_ dt: Double) {
        dayWanderer -= dt
        guard dayWanderer <= 0 else { return }
        dayWanderer = max(5, 13 - Double(wave) * 0.4)
        spawn(.wolf, inWave: false)
    }

    private mutating func spawn(_ kind: EnemyKind, inWave: Bool) {
        let t = Double.random(in: 0..<1, using: &rng)
        let x: Double, y: Double
        switch variant {
        case .bowRider:
            // Out of the fog, or from the far edge of an open Land.
            let side = entrances.randomElement(using: &rng)!, d = side.direction
            let edge = d.x != 0 ? Self.homeHalfWidth : Self.homeHalfHeight, depth = d.x != 0 ? Self.landDepthX : Self.landDepthY
            let out = edge + (isOpen(side) ? depth : 0) + 3, along = (t - 0.5) * 90
            x = baseX + d.x * out + d.y * along
            y = baseY + d.y * out + d.x * along
        case .iceSurvive:
            // Anywhere along the edge of the field.
            (x, y) = switch Int.random(in: 0..<4, using: &rng) {
            case 0: (t * width, -4)
            case 1: (width + 4, t * height)
            case 2: (t * width, height + 4)
            default: (-4, t * height)
            }
        }
        nextID += 1
        let hp = kind.baseHP * hpScale
        enemies.append(Enemy(id: nextID, kind: kind, x: x, y: y, hp: hp, maxHP: hp, inWave: inWave))
    }

    private mutating func moveHero(_ dt: Double) {
        if respawnIn > 0 {
            respawnIn -= dt
            if respawnIn <= 0 {
                respawnIn = 0
                heroX = baseX
                heroY = baseY + baseRadius + 6
                heroHP = heroMaxHP
            }
            return
        }
        if moveX != 0 || moveY != 0 {
            (heroX, heroY) = clamped(heroX + moveX * heroSpeed * dt, heroY + moveY * heroSpeed * dt)
            heroFacing = atan2(moveY, moveX)
            // Go around the Base's walls, not through them.
            let dx = heroX - baseX, dy = heroY - baseY
            let d = hypot(dx, dy)
            let wall = baseRadius + 2.5
            if d < wall {
                if d > 0.01 {
                    heroX = baseX + dx / d * wall
                    heroY = baseY + dy / d * wall
                } else {
                    heroY = baseY + wall
                }
            }
        }
        if hypot(heroX - baseX, heroY - baseY) < homeRadius {
            heroHP = min(heroMaxHP, heroHP + 6 * dt)
        } else if variant == .iceSurvive, isWarm(heroX, heroY) {
            heroHP = min(heroMaxHP, heroHP + 2 * dt)
        } else if isNight {
            // The cold bites, but never kills by itself.
            heroHP = max(min(heroHP, 5), heroHP - 1.5 * dt / perk("horse", 0.12))
        }
    }

    /// In Ice Survive, walking into the Base's yard banks the Stack.
    private mutating func bank() -> [Event] {
        guard variant == .iceSurvive, isHeroUp, carried > 0,
              hypot(heroX - baseX, heroY - baseY) < homeRadius else { return [] }
        let event = Event.banked(wood: carriedWood, meat: carriedMeat)
        wood += carriedWood
        meat += carriedMeat
        carriedWood = 0
        carriedMeat = 0
        return [event]
    }

    private mutating func spend(_ r: Resource, _ n: Int) {
        switch r {
        case .gold: gold -= n
        case .wood: wood -= n
        case .meat: meat -= n
        }
    }

    /// Standing on a Pad pours resources into it, faster for pricier levels.
    private mutating func fund(_ dt: Double) -> [Event] {
        for j in pads.indices where pads[j].rest > 0 { pads[j].rest = max(0, pads[j].rest - dt) }
        guard isHeroUp,
              let i = pads.firstIndex(where: { isShown($0) && hypot($0.x - heroX, $0.y - heroY) < Self.padRadius }),
              pads[i].rest <= 0,
              let price = price(pads[i]) else { return [] }
        if pads[i].upgrade == .repair && !needsRepair { return [] }
        let have = banked(price.resource)
        guard have > 0 else { return [] }
        let rate = max(25, Double(price.amount) / 1.5)
        let pour = min(have, price.amount - pads[i].paid, max(1, Int((rate * dt).rounded())))
        spend(price.resource, pour)
        pads[i].paid += pour
        guard pads[i].paid >= price.amount else { return [] }
        pads[i].paid = 0
        pads[i].rest = Self.padRest
        let u = pads[i].upgrade
        if u == .repair {
            repairs += 1
            baseHP = min(baseMaxHP, baseHP + 0.35 * baseMaxHP)
            for j in pads.indices where pads[j].upgrade == .barricade && pads[j].level > 0 {
                pads[j].hp = min(barricadeMaxHP(pads[j].level), pads[j].hp + barricadeMaxHP(pads[j].level) / 2)
            }
            return [.repaired]
        }
        pads[i].level += 1
        assignJobs()
        if u == .land, let side = pads[i].side { return [.cleared(side)] }
        switch u {
        case .walls, .base: baseHP = baseMaxHP
        case .hero: heroHP = heroMaxHP
        case .barricade: pads[i].hp = barricadeMaxHP(pads[i].level)
        default: break
        }
        return [.levelUp(u, pads[i].level)]
    }

    var needsRepair: Bool {
        baseHP < baseMaxHP || pads.contains { $0.upgrade == .barricade && $0.level > 0 && $0.hp < barricadeMaxHP($0.level) }
    }

    func frostRadius() -> Double { min(66, 32 + 6 * Double(level(.frost))) }

    /// How much Frost slows a chilled enemy: up to 60% by level 6, 70% at 10.
    private func frostSlow() -> Double {
        let l = Double(level(.frost))
        return min(0.6 + 0.025 * max(0, l - 6), 0.25 + 0.06 * l)
    }

    private mutating func moveEnemies(_ dt: Double) {
        let frost = level(.frost)
        let frostR = frostRadius()
        for i in enemies.indices {
            var e = enemies[i]
            if frost > 0, hypot(e.x - baseX, e.y - baseY) < frostR { e.chilled = 0.5 }
            e.chilled = max(0, e.chilled - dt)
            let slow = e.chilled > 0 ? 1 - frostSlow() : 1
            let t = target(for: e)
            let dx = t.x - e.x, dy = t.y - e.y
            let d = hypot(dx, dy)
            if d > t.reach {
                let step = min(d - t.reach, e.kind.speed * slow * dt)
                e.x += dx / d * step
                e.y += dy / d * step
            }
            enemies[i] = e
        }
    }

    private enum Target: Equatable {
        case hero, base, barricade(Int)
    }

    /// Enemies go for the Hero if it's close, then for a standing Barricade
    /// near them, else for the Base.
    private func target(for e: Enemy) -> (kind: Target, x: Double, y: Double, reach: Double) {
        if isHeroUp, hypot(heroX - e.x, heroY - e.y) < 14 + e.kind.radius + e.kind.range / 3 {
            return (.hero, heroX, heroY, e.kind.radius + 2 + e.kind.range / 2)
        }
        var best: (Int, Double)?
        for (i, p) in pads.enumerated() where p.upgrade == .barricade && p.level > 0 && p.hp > 0 {
            let d = hypot(p.x - e.x, p.y - e.y)
            if d < 18, d < (best?.1 ?? .infinity) { best = (i, d) }
        }
        if let (i, _) = best {
            return (.barricade(i), pads[i].x, pads[i].y, e.kind.radius + 3)
        }
        return (.base, baseX, baseY, baseRadius + e.kind.radius + e.kind.range)
    }

    private mutating func attack(_ dt: Double) -> [Event] {
        var events: [Event] = []
        var baseDamage = 0.0
        for i in enemies.indices {
            let e = enemies[i], t = target(for: e)
            guard hypot(t.x - e.x, t.y - e.y) <= t.reach + 0.5 else { continue }
            if e.kind == .bowman {
                enemies[i].cooldown -= dt
                guard enemies[i].cooldown <= 0 else { continue }
                enemies[i].cooldown = 1.5
                // At where its target stands now: a moving Hero can dodge it.
                projectiles.append(Projectile(kind: .enemyArrow, x: e.x, y: e.y - 2, targetID: nil, tx: t.x, ty: t.y, damage: e.kind.dps * dpsScale * 1.5))
                continue
            }
            switch t.kind {
            case .base: baseDamage += e.kind.dps * dpsScale * dt
            case .hero: heroHP -= e.kind.dps * dpsScale * dt
            case .barricade(let j): pads[j].hp = max(0, pads[j].hp - e.kind.dps * dpsScale * dt)
            }
        }
        if baseDamage > 0 {
            let before = baseHP
            baseHP -= baseDamage
            // One hit event per 10 health lost, for a gentle shake.
            if Int(before / 10) != Int(baseHP / 10) { events.append(.baseHit) }
        }
        if isHeroUp && heroHP <= 0 {
            heroHP = 0
            respawnIn = Self.heroRespawn
            // What it carried is lost in the snow.
            carriedWood = 0
            carriedMeat = 0
            for i in survivors.indices where survivors[i].state == .following { survivors[i].state = .lost }
            events.append(.heroDown)
        }
        return events
    }

    private func nearestEnemies(_ n: Int, toX x: Double, y: Double, within range: Double) -> [Enemy] {
        let near = enemies.compactMap { e -> (Enemy, Double)? in
            let d = hypot(e.x - x, e.y - y) - (variant == .iceSurvive ? e.kind.radius : 0)
            return e.hp > 0 && d < range ? (e, d) : nil
        }
        if n == 1 { return near.min { $0.1 < $1.1 }.map { [$0.0] } ?? [] }
        return near.sorted { $0.1 < $1.1 }.prefix(n).map(\.0)
    }
    private func nearestEnemy(toX x: Double, y: Double, within range: Double) -> Enemy? {
        nearestEnemies(1, toX: x, y: y, within: range).first
    }

    /// The Hero shoots (Bow Rider) or swings its ax (Ice Survive) at the
    /// nearest enemy in reach; with no enemy near, the ax chops a tree.
    private mutating func heroFights(_ dt: Double) -> [Event] {
        heroCooldown = max(0, heroCooldown - dt)
        guard isHeroUp, heroCooldown <= 0 else { return [] }
        let targets = nearestEnemies(heroTargets, toX: heroX, y: heroY, within: heroRange)
        guard let first = targets.first else { return variant == .iceSurvive ? chop() : [] }
        heroCooldown = heroInterval
        swingTimer = 0.2
        switch variant {
        case .bowRider:
            for t in targets {
                projectiles.append(Projectile(kind: .arrow, x: heroX, y: heroY, targetID: t.id, tx: t.x, ty: t.y, damage: heroDamage))
            }
        case .iceSurvive:
            heroFacing = atan2(first.y - heroY, first.x - heroX)
            for t in targets {
                if let i = enemies.firstIndex(where: { $0.id == t.id }) { enemies[i].hp -= heroDamage }
            }
            dropFallen()
        }
        return []
    }

    private mutating func chop() -> [Event] {
        guard let i = trees.indices.filter({ trees[$0].wood > 0 && hypot(trees[$0].x - heroX, trees[$0].y - heroY) < 6.5 })
            .min(by: { hypot(trees[$0].x - heroX, trees[$0].y - heroY) < hypot(trees[$1].x - heroX, trees[$1].y - heroY) })
        else { return [] }
        guard carried < stackSize else {
            heroCooldown = 1
            return [.stackFull]
        }
        heroCooldown = chopInterval
        swingTimer = 0.2
        heroFacing = atan2(trees[i].y - heroY, trees[i].x - heroX)
        trees[i].wood -= 1
        carriedWood += 1
        if trees[i].wood == 0 { trees[i].regrowIn = Self.treeRegrow }
        return []
    }

    private mutating func growTrees(_ dt: Double) {
        for i in trees.indices where trees[i].wood == 0 {
            trees[i].regrowIn -= dt
            if trees[i].regrowIn <= 0 {
                trees[i].wood = Self.treeWood
                trees[i].regrowIn = 0
            }
        }
    }

    /// Everything built that shoots: from the Base's own walls, or from where
    /// it stands. A Watchtower needs its survivor, and the warmth.
    private mutating func defend(_ dt: Double) {
        let power = perk("weapons", variant == .bowRider ? 0.08 : 0.1)
        for i in pads.indices where pads[i].level > 0 {
            pads[i].cooldown = max(0, pads[i].cooldown - dt)
            pads[i].sinceShot += dt
            let p = pads[i], l = p.level
            guard p.cooldown <= 0 else { continue }
            var shot: (kind: Projectile.Kind, target: Enemy?, every: Double, damage: Double)?
            switch p.upgrade {
            case .archers:
                shot = (.towerArrow, nearestEnemy(toX: baseX, y: baseY, within: 52 + 3 * Double(l)), 0.9 * pow(0.9, Double(l - 1)), 5 * growth(l, 0.4))
            case .camp:
                shot = (.towerArrow, nearestEnemy(toX: p.x, y: p.y, within: 36 + 2 * Double(l)), 1.0 * pow(0.92, Double(l - 1)), 5 * growth(l, 0.4))
            case .catapult:
                shot = (.stone, nearestEnemy(toX: baseX, y: baseY, within: 78), 3.2 * pow(0.94, Double(l - 1)), 16 * growth(l, 0.45))
            case .ballista:
                let inRange = enemies.filter { $0.hp > 0 && hypot($0.x - baseX, $0.y - baseY) < 100 }
                shot = (.bolt, inRange.max { $0.hp < $1.hp }, 2.6 * pow(0.94, Double(l - 1)), 42 * growth(l, 0.45))
            case .tower where isWorking(i):
                shot = (.spear, nearestEnemy(toX: p.x, y: p.y, within: 36 + 2 * Double(l)), 0.95 * pow(0.91, Double(l - 1)), 5.5 * growth(l, 0.4))
            default: break
            }
            guard let shot, let t = shot.target else { continue }
            pads[i].cooldown = shot.every
            pads[i].sinceShot = 0
            let fromBase = p.upgrade == .archers
            projectiles.append(Projectile(kind: shot.kind, x: fromBase ? baseX : p.x, y: fromBase ? baseY - 6 : p.y - 5,
                                          targetID: shot.kind == .stone ? nil : t.id, tx: t.x, ty: t.y, damage: shot.damage * power))
        }
    }

    /// Mines pay gold, and workers bring wood and meat straight to the stores.
    private mutating func produce(_ dt: Double) -> [Event] {
        var events: [Event] = []
        for i in pads.indices where pads[i].level > 0 {
            let p = pads[i]
            let resource: Resource, batch: Double
            switch p.upgrade {
            case .mine:
                (resource, batch) = (.gold, 4 * mineRate(p.level))
                pads[i].made += mineRate(p.level) * dt
            case .sawmill, .hut:
                guard isWorking(i) else { continue }
                (resource, batch) = (p.upgrade == .sawmill ? .wood : .meat, 1)
                pads[i].made += output(p) * Double(workers(at: i)) * dt
            default: continue
            }
            let n = Int(pads[i].made)
            guard n >= Int(batch.rounded(.up)) else { continue }
            pads[i].made -= Double(n)
            add(resource, n)
            events.append(.earned(resource, n, x: p.x, y: p.y))
        }
        return events
    }

    // MARK: - Survivors and the fire

    /// At night the Furnace burns wood. Without any, its warmth fades.
    private mutating func burn(_ dt: Double) -> [Event] {
        guard isNight else {
            heat = min(1, heat + dt / 6)
            isFireOut = false
            return []
        }
        burned += burnRate * dt
        if burned >= 1, wood > 0 {
            burned -= 1
            wood -= 1
        }
        if wood > 0 || burned < 1 {
            heat = min(1, heat + dt / 6)
            if heat == 1 { isFireOut = false }
            return []
        }
        burned = 1
        heat = max(0.4, heat - dt / 18)
        guard !isFireOut, heat < 0.8 else { return [] }
        isFireOut = true
        return [.fireOut]
    }

    /// New survivors turn up in the snow, never more than 3 at once.
    private mutating func strand() {
        let n = wave > 0 && wave.isMultiple(of: 3) ? 2 : 1
        for _ in 0..<n where survivors.count(where: { $0.state == .lost }) < 3 {
            let a = Double.random(in: 0..<(2 * .pi), using: &rng), far = Double.random(in: 74...84, using: &rng)
            nextID += 1
            survivors.append(Survivor(id: nextID, x: min(width - 8, max(8, baseX + cos(a) * far)), y: baseY + sin(a) * far))
        }
    }

    private mutating func moveSurvivors(_ dt: Double) -> [Event] {
        var events: [Event] = []
        sinceNoRoom += dt
        for i in survivors.indices {
            var s = survivors[i]
            func walk(to x: Double, _ y: Double, stop: Double, speed: Double) {
                let d = hypot(x - s.x, y - s.y)
                guard d > stop else { return }
                let step = min(d - stop, speed * dt)
                s.x += (x - s.x) / d * step
                s.y += (y - s.y) / d * step
            }
            switch s.state {
            case .lost:
                guard isHeroUp, hypot(s.x - heroX, s.y - heroY) < 7 else { continue }
                if population < room {
                    s.state = .following
                } else if sinceNoRoom > 4 {
                    sinceNoRoom = 0
                    events.append(.noRoom)
                }
            case .following:
                let ahead = survivors[..<i].count { $0.state == .following }
                walk(to: heroX, heroY, stop: 4 + 3 * Double(ahead), speed: heroSpeed)
                if hypot(s.x - baseX, s.y - baseY) < max(24, warmth - 6) {
                    s.state = .home
                    survivors[i] = s
                    assignJobs()
                    events.append(.rescued(survivors.count { $0.state == .home }))
                    continue
                }
            case .home:
                // At its job, or by the fire. Workers stand side by side.
                if let j = s.job, isWarm(pads[j].x, pads[j].y) {
                    let place = survivors[..<i].count { $0.job == j }
                    walk(to: pads[j].x + Double(place * 4) - 4, pads[j].y + 4, stop: 0.3, speed: 14)
                } else {
                    let a = Double(i) * 2.4
                    walk(to: baseX + cos(a) * (baseRadius + 5), baseY + sin(a) * (baseRadius + 5), stop: 0.3, speed: 14)
                }
            }
            survivors[i] = s
        }
        return events
    }

    /// Everyone home gets a job: Watchtowers first, then the emptiest
    /// Sawmill or Hut.
    private mutating func assignJobs() {
        var open = pads.indices.map { jobs(pads[$0]) }
        let order = pads.indices.filter { pads[$0].upgrade == .tower } + [0, 1, 2].flatMap { k in
            pads.indices.filter { pads[$0].upgrade != .tower && open[$0] > k }
        }
        var queue = order.filter { i in
            guard open[i] > 0 else { return false }
            open[i] -= 1
            return true
        }[...]
        // The first tower, then a worker, then the other towers.
        if queue.count > 2, let work = queue.firstIndex(where: { pads[$0].upgrade != .tower }), work > 1 {
            let job = queue.remove(at: work)
            queue.insert(job, at: 1)
        }
        for i in survivors.indices where survivors[i].state == .home { survivors[i].job = queue.popFirst() }
    }

    private mutating func moveProjectiles(_ dt: Double) -> [Event] {
        var events: [Event] = []
        var kept: [Projectile] = []
        for var p in projectiles {
            if let id = p.targetID {
                guard let e = enemies.first(where: { $0.id == id && $0.hp > 0 }) else { continue }
                p.tx = e.x
                p.ty = e.y
            }
            let speed = switch p.kind { case .stone: 70.0; case .enemyArrow: 65.0; default: 150.0 }
            let dx = p.tx - p.x, dy = p.ty - p.y
            let d = hypot(dx, dy)
            let step = speed * dt
            if d > step {
                p.x += dx / d * step
                p.y += dy / d * step
                kept.append(p)
                continue
            }
            // Arrived.
            if p.kind == .stone {
                let splash = 9 + 0.7 * Double(level(.catapult))
                for i in enemies.indices where hypot(enemies[i].x - p.tx, enemies[i].y - p.ty) < splash + enemies[i].kind.radius {
                    enemies[i].hp -= p.damage
                }
                events.append(.splash(x: p.tx, y: p.ty))
            } else if p.kind == .enemyArrow {
                if isHeroUp, hypot(heroX - p.tx, heroY - p.ty) < 3.5 {
                    heroHP -= p.damage
                } else if hypot(baseX - p.tx, baseY - p.ty) < baseRadius {
                    baseHP -= p.damage
                    events.append(.baseHit)
                }
            } else if let id = p.targetID, let i = enemies.firstIndex(where: { $0.id == id }) {
                enemies[i].hp -= p.damage
            }
        }
        projectiles = kept
        dropFallen()
        return events
    }

    /// Fallen enemies leave their bounty on the ground.
    private mutating func dropFallen() {
        for e in enemies where e.hp <= 0 {
            kills += 1
            nextID += 1
            pickups.append(Pickup(id: nextID, x: e.x, y: e.y, value: max(1, Int((Double(bounty(e.kind, wave: wave)) * (variant == .bowRider ? perk("income", 0.05) : 1)).rounded())), resource: e.kind.drop))
        }
        enemies.removeAll { $0.hp <= 0 }
    }

    /// Pickups drift to a nearby Hero and are taken on touch: gold straight
    /// into the purse, meat onto the Stack if there's room.
    private mutating func collect() -> [Event] {
        guard isHeroUp else { return [] }
        var events: [Event] = []
        var kept: [Pickup] = []
        let dt = 1.0 / 30
        for var p in pickups {
            let room = p.resource == .gold ? Int.max : stackSize - carried
            let dx = heroX - p.x, dy = heroY - p.y
            let d = hypot(dx, dy)
            if room > 0, d < 3.5 {
                let take = min(room, p.value)
                switch p.resource {
                case .gold: gold += take
                case .meat: carriedMeat += take
                case .wood: carriedWood += take
                }
                p.value -= take
                if p.value == 0 { continue }
                events.append(.stackFull)
            } else if room > 0, d < 14 {
                let step = min(d, 70 * dt)
                p.x += dx / d * step
                p.y += dy / d * step
            }
            kept.append(p)
        }
        pickups = kept
        return events
    }

    // MARK: - Test setup

    mutating func place(_ enemy: Enemy) { enemies.append(enemy) }
    mutating func setLevel(_ u: Upgrade, _ n: Int) {
        for i in pads.indices where pads[i].upgrade == u { pads[i].level = n }
        assignJobs()
    }
    mutating func stripSurvivors() { survivors = [] }
    mutating func setHero(x: Double, y: Double) { heroX = x; heroY = y }
    mutating func addGold(_ n: Int) { gold += n }
    mutating func add(_ r: Resource, _ n: Int) {
        switch r {
        case .gold: gold += n
        case .wood: wood += n
        case .meat: meat += n
        }
    }
    mutating func skipToWave() { nextWaveIn = 0 }
    mutating func damageBase(_ n: Double) { baseHP -= n }
}

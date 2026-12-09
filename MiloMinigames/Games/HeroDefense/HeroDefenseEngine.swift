import Foundation

/// The shared rules behind the hero defense Minigames, Bow Rider and Ice
/// Survive. A Hero moves around an open field with the Base in the middle.
/// Waves of enemies walk in from the edges to tear the Base down; the Hero
/// fights them, gathers resources, and spends them at Pads around the Base
/// to upgrade its defenses and itself. The game ends when the Base falls;
/// the score is the number of waves survived.
///
/// - Bow Rider: a mounted archer. Enemies drop gold, picked up on touch and
///   spent straight away.
/// - Ice Survive: an ax hero. Trees give wood and animals drop meat, carried
///   in a limited Stack that has to be walked home to the Base to spend.
///   Days are quiet, with a few wolves about; each wave comes at night.
///
/// Positions are in field units, y growing downward.
struct HeroDefenseEngine: Codable, Equatable, Sendable {
    static let width = 160.0
    static let height = 240.0
    static let baseX = width / 2
    static let baseY = height / 2
    /// The Base's walls: enemies stop here to attack.
    static let baseRadius = 11.0
    /// Inside this the Hero heals and, in Ice Survive, banks its Stack.
    static let homeRadius = 22.0
    static let padRadius = 5.5
    static let maxLevel = 10
    /// Ice Survive's Base stops at 6: its levels set the Stack and unlock
    /// the Build Spots.
    static let baseMaxLevel = 6
    /// Seconds a Pad rests after a level is bought before it takes more.
    static let padRest = 0.75
    static let heroRespawn = 5.0
    /// Seconds over which a wave's enemies arrive.
    static let waveSpread = 10.0
    /// Wood a full tree holds, and seconds a felled one takes to grow back.
    static let treeWood = 5
    static let treeRegrow = 45.0

    /// Which Minigame these rules are playing.
    enum Variant: String, Codable, Sendable {
        case bowRider, iceSurvive
    }

    enum Resource: String, Codable, CaseIterable, Sendable {
        case gold, wood, meat
    }

    struct Price: Equatable, Sendable {
        let resource: Resource
        let amount: Int
    }

    // MARK: - Pads

    /// Something to upgrade or build at a Pad.
    enum Upgrade: String, Codable, CaseIterable, Sendable {
        /// Archers on the Tower shoot the nearest enemy in range (Bow Rider).
        case archers
        /// Throws stones that hit everything near where they land (Bow Rider).
        case catapult
        /// Slows enemies near the Base (Bow Rider).
        case frost
        /// More Base health, and repairs it (Bow Rider).
        case walls
        /// The Hero's weapon, health and speed.
        case hero
        /// Spear throwers on the Tower (Ice Survive).
        case tower
        /// The Base itself: a bigger Stack, more health, more Build Spots
        /// (Ice Survive).
        case base
        /// Mends the Base and every Barricade (Ice Survive).
        case repair
        /// A Build Spot for a wooden wall that enemies stop to break (Ice Survive).
        case barricade
        /// A Build Spot for a spear thrower (Ice Survive).
        case post
    }

    struct Pad: Codable, Equatable, Sendable {
        var upgrade: Upgrade
        var x: Double
        var y: Double
        var level: Int
        /// Put toward the next level, in the Pad's resource.
        var paid = 0
        /// The Base level a Build Spot needs before it can be built.
        var unlockAt = 0
        /// A Barricade's health.
        var hp = 0.0
        /// Seconds until a Post throws again.
        var cooldown = 0.0
        /// Seconds until the Pad takes resources again after a level-up.
        var rest = 0.0
    }

    // MARK: - Enemies

    enum EnemyKind: String, Codable, CaseIterable, Sendable {
        case raider, runner, brute, warlord
        case wolf, bear, greatBear

        var radius: Double {
            switch self {
            case .raider: 2.6
            case .runner: 2.1
            case .brute: 4.2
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
            case .warlord: 6.5
            case .wolf: 15
            case .bear: 8
            case .greatBear: 6.5
            }
        }

        /// Damage a second while attacking.
        var dps: Double {
            switch self {
            case .raider: 4
            case .runner: 3
            case .brute: 9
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
            case .warlord: 80
            case .wolf: 2
            case .bear: 5
            case .greatBear: 15
            }
        }

        var drop: Resource {
            switch self {
            case .raider, .runner, .brute, .warlord: .gold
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
        enum Kind: String, Codable, Sendable { case arrow, towerArrow, stone, spear }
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
    let difficulty: PuzzleDifficulty
    private(set) var heroX = baseX
    private(set) var heroY = baseY + 30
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
    private var archerCooldown = 0.0
    private var catapultCooldown = 0.0
    private var dayWanderer = 0.0
    private var nextID = 0
    private var rng: SeededGenerator

    init(variant: Variant = .bowRider, difficulty: PuzzleDifficulty, seed: UInt64) {
        self.variant = variant
        self.difficulty = difficulty
        rng = SeededGenerator(seed: seed)
        pads = Self.startingPads(variant)
        nextWaveIn = Self.firstWaveDelay(variant)
        heroHP = 0
        baseHP = 0
        heroHP = heroMaxHP
        baseHP = baseMaxHP
        if variant == .iceSurvive {
            trees = Self.plantTrees(&rng)
            dayWanderer = 12
        }
    }

    static func firstWaveDelay(_ v: Variant) -> Double {
        switch v {
        case .bowRider: 8
        case .iceSurvive: 60
        }
    }

    /// Seconds between waves: a short break in Bow Rider, a day in Ice Survive.
    var waveBreak: Double {
        switch variant {
        case .bowRider: 10
        case .iceSurvive: 45
        }
    }

    static func startingPads(_ v: Variant) -> [Pad] {
        func at(_ u: Upgrade, _ deg: Double, ring: Double, level: Int = 0, unlockAt: Int = 0) -> Pad {
            let a = deg * .pi / 180
            return Pad(upgrade: u, x: baseX + cos(a) * ring, y: baseY + sin(a) * ring, level: level, unlockAt: unlockAt)
        }
        switch v {
        case .bowRider:
            // The Archers and Walls start at level 1, so the Base isn't defenseless.
            return [
                at(.archers, -90, ring: 26, level: 1), at(.catapult, -18, ring: 26), at(.frost, 54, ring: 26),
                at(.walls, 126, ring: 26, level: 1), at(.hero, 198, ring: 26),
            ]
        case .iceSurvive:
            var pads = [
                at(.tower, -90, ring: 24, level: 1), at(.base, 0, ring: 24, level: 1),
                at(.hero, 90, ring: 24), at(.repair, 180, ring: 24),
            ]
            // Build Spots in an outer ring, alternating walls and posts; the
            // Base unlocks more of them as it grows.
            for k in 0..<8 {
                let unlock = k < 4 ? 1 : k < 6 ? 2 : 3
                pads.append(at(k.isMultiple(of: 2) ? .barricade : .post, -67.5 + Double(k) * 45, ring: 40, unlockAt: unlock))
            }
            return pads
        }
    }

    /// Trees around the field, away from the Base and its Build Spots.
    static func plantTrees(_ rng: inout SeededGenerator) -> [Tree] {
        var trees: [Tree] = []
        var tries = 0
        while trees.count < 28, tries < 2000 {
            tries += 1
            let x = Double.random(in: 8...(width - 8), using: &rng)
            let y = Double.random(in: 8...(height - 8), using: &rng)
            guard hypot(x - baseX, y - baseY) > 52,
                  trees.allSatisfy({ hypot($0.x - x, $0.y - y) > 11 }) else { continue }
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
    var heroMaxHP: Double { 60 + 18 * Double(heroLevel) }
    var heroSpeed: Double {
        switch variant {
        case .bowRider: 44 + 5 * Double(heroLevel)
        case .iceSurvive: 34 + 4 * Double(heroLevel)
        }
    }
    var heroRange: Double {
        switch variant {
        case .bowRider: 40 + 2 * Double(heroLevel)
        case .iceSurvive: 4.5
        }
    }
    var heroDamage: Double {
        switch variant {
        case .bowRider: 6 * (1 + 0.35 * Double(heroLevel))
        case .iceSurvive: 9 * (1 + 0.35 * Double(heroLevel))
        }
    }
    var heroInterval: Double { 0.55 * pow(0.9, Double(heroLevel)) }
    /// Seconds per chop of a tree.
    var chopInterval: Double { 0.55 * pow(0.88, Double(heroLevel)) }
    /// How much the Hero can carry: grows with the Base.
    var stackSize: Int { [10, 15, 20, 30, 40, 50][min(5, max(0, level(.base) - 1))] }
    var baseMaxHP: Double {
        150 + 100 * Double(level(.walls)) + 100 * Double(max(0, level(.base) - 1))
    }
    func barricadeMaxHP(_ level: Int) -> Double { 70 * Double(level) }

    /// What the next level of this Pad costs, or nil at the top (or if it
    /// isn't unlocked yet).
    static func maxLevel(_ u: Upgrade) -> Int { u == .base ? baseMaxLevel : maxLevel }

    func price(_ pad: Pad) -> Price? {
        guard pad.level < Self.maxLevel(pad.upgrade), pad.unlockAt <= level(.base) else { return nil }
        let l = Double(pad.level)
        // Each of the first 6 levels costs 1.65x the last; levels 7-10, 1.45x.
        func grow(_ start: Double) -> Int {
            Int((start * pow(1.65, min(l, 5)) * pow(1.45, max(0, l - 5))).rounded())
        }
        switch pad.upgrade {
        case .archers: return Price(resource: .gold, amount: grow(20))
        case .catapult: return Price(resource: .gold, amount: grow(35))
        case .frost: return Price(resource: .gold, amount: grow(30))
        case .walls: return Price(resource: .gold, amount: grow(25))
        case .hero:
            return variant == .bowRider ? Price(resource: .gold, amount: grow(25)) : Price(resource: .meat, amount: grow(6))
        case .tower: return Price(resource: .wood, amount: grow(12))
        case .base: return Price(resource: .wood, amount: Int((25 * pow(1.8, l - 1)).rounded()))
        case .barricade: return Price(resource: .wood, amount: grow(8))
        case .post: return Price(resource: .meat, amount: grow(5))
        case .repair: return Price(resource: .meat, amount: 6 + 3 * repairs)
        }
    }

    /// The price of the first Pad of this kind, in its resource.
    func cost(_ u: Upgrade) -> Int? { pad(u).flatMap(price)?.amount }

    /// How tough enemies start on this difficulty.
    private var difficultyStart: Double {
        switch difficulty {
        case .easy: 0.75
        case .medium: 1
        case .hard: 1.2
        }
    }

    /// How fast enemies toughen from wave to wave on this difficulty.
    private var difficultyGrowth: Double {
        switch difficulty {
        case .easy: 0.8
        case .medium: 1
        case .hard: 1.3
        }
    }

    /// Per-game growth: health gains `hpLinear` a wave up to wave
    /// `HeroDefenseEngine.hpKnee`, then compounds by `hpCompound` a wave;
    /// damage gains `dpsLinear` a wave throughout.
    private var hpLinear: Double { variant == .bowRider ? 0.13 : 0.20 }
    private var hpCompound: Double { variant == .bowRider ? 0.17 : 0.16 }
    private var dpsLinear: Double { variant == .bowRider ? 0.08 : 0.08 }
    static let hpKnee = 10

    /// Enemy health against wave `n`'s, as a multiple of each kind's base.
    func hpScale(wave n: Int) -> Double {
        let g = difficultyGrowth
        let w = max(1, n)
        let early = 1 + hpLinear * g * Double(min(w, Self.hpKnee) - 1)
        return difficultyStart * early * pow(1 + hpCompound * g, Double(max(0, w - Self.hpKnee)))
    }

    private var hpScale: Double { hpScale(wave: wave) }

    /// Enemy damage in wave `n`, as a multiple of each kind's base.
    func dpsScale(wave n: Int) -> Double { 1 + dpsLinear * difficultyGrowth * Double(max(1, n) - 1) }

    private var dpsScale: Double { dpsScale(wave: wave) }

    /// What a fallen enemy drops in wave `n`: a little more each wave.
    func bounty(_ kind: EnemyKind, wave n: Int) -> Int {
        Int((Double(kind.bounty) * (1 + 0.04 * Double(max(1, n) - 1))).rounded())
    }

    private var countScale: Double {
        switch difficulty {
        case .easy: 0.8
        case .medium: 1
        case .hard: 1.15
        }
    }

    /// Gold for beating wave `n` in Bow Rider, paid straight into the purse.
    func waveBonus(_ n: Int) -> Int { 5 + 2 * n }

    /// Which enemies wave `n` sends.
    func roster(wave n: Int) -> [EnemyKind] {
        func count(_ x: Double) -> Int { Int((x * countScale).rounded()) }
        var kinds: [EnemyKind] = []
        switch variant {
        case .bowRider:
            kinds += Array(repeating: .raider, count: count(Double(3 + 2 * n)))
            if n >= 3 { kinds += Array(repeating: .runner, count: count(Double(n))) }
            if n >= 4 { kinds += Array(repeating: .brute, count: count(Double(n / 3))) }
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
        events += bank()
        events += fund(dt)
        moveEnemies(dt)
        events += attack(dt)
        events += heroFights(dt)
        towerShoots(dt)
        postsThrow(dt)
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
                if variant == .bowRider { gold += waveBonus(wave) }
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
        let every: Double = switch difficulty {
        case .easy: 16
        case .medium: 12
        case .hard: 9
        }
        dayWanderer = max(4, every - Double(wave) * 0.5)
        spawn(.wolf, inWave: false)
    }

    private mutating func spawn(_ kind: EnemyKind, inWave: Bool) {
        // Anywhere along the edge of the field.
        let t = Double.random(in: 0..<1, using: &rng)
        let side = Int.random(in: 0..<4, using: &rng)
        let (x, y): (Double, Double) = switch side {
        case 0: (t * Self.width, -4)
        case 1: (Self.width + 4, t * Self.height)
        case 2: (t * Self.width, Self.height + 4)
        default: (-4, t * Self.height)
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
                heroX = Self.baseX
                heroY = Self.baseY + Self.baseRadius + 6
                heroHP = heroMaxHP
            }
            return
        }
        if moveX != 0 || moveY != 0 {
            heroX = min(Self.width - 3, max(3, heroX + moveX * heroSpeed * dt))
            heroY = min(Self.height - 3, max(3, heroY + moveY * heroSpeed * dt))
            heroFacing = atan2(moveY, moveX)
            // Go around the Base's walls, not through them.
            let dx = heroX - Self.baseX, dy = heroY - Self.baseY
            let d = hypot(dx, dy)
            let wall = Self.baseRadius + 2.5
            if d < wall {
                if d > 0.01 {
                    heroX = Self.baseX + dx / d * wall
                    heroY = Self.baseY + dy / d * wall
                } else {
                    heroY = Self.baseY + wall
                }
            }
        }
        if hypot(heroX - Self.baseX, heroY - Self.baseY) < Self.homeRadius {
            heroHP = min(heroMaxHP, heroHP + 6 * dt)
        }
    }

    /// In Ice Survive, walking into the Base's yard banks the Stack.
    private mutating func bank() -> [Event] {
        guard variant == .iceSurvive, isHeroUp, carried > 0,
              hypot(heroX - Self.baseX, heroY - Self.baseY) < Self.homeRadius else { return [] }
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
              let i = pads.firstIndex(where: { hypot($0.x - heroX, $0.y - heroY) < Self.padRadius }),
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

    func frostRadius() -> Double { min(60, 26 + 6 * Double(level(.frost))) }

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
            if frost > 0, hypot(e.x - Self.baseX, e.y - Self.baseY) < frostR { e.chilled = 0.5 }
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
        if isHeroUp, hypot(heroX - e.x, heroY - e.y) < 14 + e.kind.radius {
            return (.hero, heroX, heroY, e.kind.radius + 2)
        }
        var best: (Int, Double)?
        for (i, p) in pads.enumerated() where p.upgrade == .barricade && p.level > 0 && p.hp > 0 {
            let d = hypot(p.x - e.x, p.y - e.y)
            if d < 18, d < (best?.1 ?? .infinity) { best = (i, d) }
        }
        if let (i, _) = best {
            return (.barricade(i), pads[i].x, pads[i].y, e.kind.radius + 3)
        }
        return (.base, Self.baseX, Self.baseY, Self.baseRadius + e.kind.radius)
    }

    private mutating func attack(_ dt: Double) -> [Event] {
        var events: [Event] = []
        var baseDamage = 0.0
        for e in enemies {
            let t = target(for: e)
            guard hypot(t.x - e.x, t.y - e.y) <= t.reach + 0.5 else { continue }
            switch t.kind {
            case .base: baseDamage += e.kind.dps * dpsScale * dt
            case .hero: heroHP -= e.kind.dps * dpsScale * dt
            case .barricade(let i): pads[i].hp = max(0, pads[i].hp - e.kind.dps * dpsScale * dt)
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
            events.append(.heroDown)
        }
        return events
    }

    private func nearestEnemy(toX x: Double, y: Double, within range: Double) -> Enemy? {
        var best: Enemy?
        var bestD = range
        for e in enemies where e.hp > 0 {
            let d = hypot(e.x - x, e.y - y) - (variant == .iceSurvive ? e.kind.radius : 0)
            if d < bestD {
                bestD = d
                best = e
            }
        }
        return best
    }

    /// The Hero shoots (Bow Rider) or swings its ax (Ice Survive) at the
    /// nearest enemy in reach; with no enemy near, the ax chops a tree.
    private mutating func heroFights(_ dt: Double) -> [Event] {
        heroCooldown = max(0, heroCooldown - dt)
        guard isHeroUp, heroCooldown <= 0 else { return [] }
        let target = nearestEnemy(toX: heroX, y: heroY, within: heroRange)
        switch variant {
        case .bowRider:
            guard let target else { return [] }
            heroCooldown = heroInterval
            projectiles.append(Projectile(kind: .arrow, x: heroX, y: heroY, targetID: target.id,
                                          tx: target.x, ty: target.y, damage: heroDamage))
            return []
        case .iceSurvive:
            if let target, let i = enemies.firstIndex(where: { $0.id == target.id }) {
                heroCooldown = heroInterval
                swingTimer = 0.2
                heroFacing = atan2(target.y - heroY, target.x - heroX)
                enemies[i].hp -= heroDamage
                dropFallen()
                return []
            }
            return chop()
        }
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

    private var rangedLevel: Int { level(.archers) + level(.tower) }

    private mutating func towerShoots(_ dt: Double) {
        let archers = rangedLevel
        archerCooldown = max(0, archerCooldown - dt)
        if archers > 0, archerCooldown <= 0,
           let t = nearestEnemy(toX: Self.baseX, y: Self.baseY, within: 48 + 4 * Double(archers)) {
            archerCooldown = 0.9 * pow(0.88, Double(archers - 1))
            let kind: Projectile.Kind = variant == .iceSurvive ? .spear : .towerArrow
            projectiles.append(Projectile(kind: kind, x: Self.baseX, y: Self.baseY - 6, targetID: t.id,
                                          tx: t.x, ty: t.y, damage: 5 * (1 + 0.4 * Double(archers - 1))))
        }
        let catapult = level(.catapult)
        catapultCooldown = max(0, catapultCooldown - dt)
        if catapult > 0, catapultCooldown <= 0,
           let t = nearestEnemy(toX: Self.baseX, y: Self.baseY, within: 75) {
            catapultCooldown = 3.2 * pow(0.92, Double(catapult - 1))
            projectiles.append(Projectile(kind: .stone, x: Self.baseX, y: Self.baseY, targetID: nil,
                                          tx: t.x, ty: t.y, damage: 16 * (1 + 0.45 * Double(catapult - 1))))
        }
    }

    /// Each built Post throws spears at the nearest enemy in range.
    private mutating func postsThrow(_ dt: Double) {
        for i in pads.indices where pads[i].upgrade == .post && pads[i].level > 0 {
            pads[i].cooldown = max(0, pads[i].cooldown - dt)
            let l = Double(pads[i].level)
            guard pads[i].cooldown <= 0,
                  let t = nearestEnemy(toX: pads[i].x, y: pads[i].y, within: 30 + 3 * l) else { continue }
            pads[i].cooldown = 1.1 * pow(0.9, l - 1)
            projectiles.append(Projectile(kind: .spear, x: pads[i].x, y: pads[i].y, targetID: t.id,
                                          tx: t.x, ty: t.y, damage: 5 * (1 + 0.4 * (l - 1))))
        }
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
            let speed = p.kind == .stone ? 70.0 : 150.0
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
                let splash = 9 + Double(level(.catapult))
                for i in enemies.indices where hypot(enemies[i].x - p.tx, enemies[i].y - p.ty) < splash + enemies[i].kind.radius {
                    enemies[i].hp -= p.damage
                }
                events.append(.splash(x: p.tx, y: p.ty))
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
            pickups.append(Pickup(id: nextID, x: e.x, y: e.y, value: bounty(e.kind, wave: wave), resource: e.kind.drop))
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

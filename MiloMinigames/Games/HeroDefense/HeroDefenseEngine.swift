import Foundation

/// The shared rules behind the hero defense Minigames (Bow Rider first).
/// A Hero moves around an open field with the Base in the middle. Waves of
/// enemies walk in from the edges to tear the Base down; the Hero fights
/// them, gathers what they leave, and spends it at Pads around the Base to
/// upgrade its defenses and itself. The game ends when the Base falls;
/// the score is the number of waves survived.
///
/// Positions are in field units, y growing downward.
struct HeroDefenseEngine: Codable, Equatable, Sendable {
    static let width = 160.0
    static let height = 240.0
    static let baseX = width / 2
    static let baseY = height / 2
    /// The Base's walls: enemies stop here to attack.
    static let baseRadius = 11.0
    /// Inside this the Hero heals.
    static let homeRadius = 22.0
    static let padRadius = 5.5
    static let maxLevel = 6
    static let heroRespawn = 5.0
    static let firstWaveDelay = 8.0
    static let waveBreak = 10.0
    /// Seconds over which a wave's enemies arrive.
    static let waveSpread = 10.0

    /// Which Minigame these rules are playing.
    enum Variant: String, Codable, Sendable {
        case bowRider
    }

    // MARK: - Pads

    /// Something to upgrade at a Pad.
    enum Upgrade: String, Codable, CaseIterable, Sendable {
        /// Archers on the Tower shoot the nearest enemy in range.
        case archers
        /// Throws stones that hit everything near where they land.
        case catapult
        /// Slows enemies near the Base.
        case frost
        /// More Base health, and repairs it.
        case walls
        /// The Hero's weapon, health and speed.
        case hero
    }

    struct Pad: Codable, Equatable, Sendable {
        var upgrade: Upgrade
        var x: Double
        var y: Double
        var level: Int
        /// Gold put toward the next level.
        var paid = 0
    }

    // MARK: - Enemies

    enum EnemyKind: String, Codable, CaseIterable, Sendable {
        case raider, runner, brute, warlord

        var radius: Double {
            switch self {
            case .raider: 2.6
            case .runner: 2.1
            case .brute: 4.2
            case .warlord: 6.5
            }
        }

        var baseHP: Double {
            switch self {
            case .raider: 14
            case .runner: 8
            case .brute: 60
            case .warlord: 260
            }
        }

        /// Units a second.
        var speed: Double {
            switch self {
            case .raider: 11
            case .runner: 20
            case .brute: 7.5
            case .warlord: 6.5
            }
        }

        /// Damage a second while attacking.
        var dps: Double {
            switch self {
            case .raider: 4
            case .runner: 3
            case .brute: 9
            case .warlord: 12
            }
        }

        /// Gold it drops.
        var bounty: Int {
            switch self {
            case .raider: 4
            case .runner: 3
            case .brute: 14
            case .warlord: 80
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
    }

    /// Gold on the ground.
    struct Pickup: Codable, Equatable, Sendable {
        var id: Int
        var x: Double
        var y: Double
        var value: Int
    }

    struct Projectile: Codable, Equatable, Sendable {
        enum Kind: String, Codable, Sendable { case arrow, towerArrow, stone }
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
        case waveStarted(Int)
        case waveCleared(Int)
        case heroDown
        case baseHit
        case splash(x: Double, y: Double)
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
    private(set) var gold = 0
    private(set) var pads: [Pad]
    private(set) var enemies: [Enemy] = []
    private(set) var pickups: [Pickup] = []
    private(set) var projectiles: [Projectile] = []
    /// The wave under way, or the last one if between waves.
    private(set) var wave = 0
    /// Waves fully beaten.
    private(set) var wavesSurvived = 0
    private(set) var kills = 0
    /// Seconds until the next wave, while between waves.
    private(set) var nextWaveIn = firstWaveDelay
    private(set) var isOver = false
    private(set) var elapsed = 0.0
    /// An enemy of this wave still to walk in, and seconds until it does.
    private struct Incoming: Codable, Equatable, Sendable {
        var kind: EnemyKind
        var at: Double
    }

    private var incoming: [Incoming] = []
    private var moveX = 0.0
    private var moveY = 0.0
    private var heroCooldown = 0.0
    private var archerCooldown = 0.0
    private var catapultCooldown = 0.0
    private var nextID = 0
    private var rng: SeededGenerator

    init(variant: Variant = .bowRider, difficulty: PuzzleDifficulty, seed: UInt64) {
        self.variant = variant
        self.difficulty = difficulty
        rng = SeededGenerator(seed: seed)
        pads = Self.startingPads
        heroHP = 0
        baseHP = 0
        heroHP = heroMaxHP
        baseHP = baseMaxHP
    }

    /// Five Pads around the Base. The Archers and Walls start at level 1,
    /// so the Base isn't defenseless.
    static var startingPads: [Pad] {
        let ring = 26.0
        let spots: [(Upgrade, Double, Int)] = [
            (.archers, -90, 1), (.catapult, -18, 0), (.frost, 54, 0), (.walls, 126, 1), (.hero, 198, 0),
        ]
        return spots.map { u, deg, level in
            let a = deg * .pi / 180
            return Pad(upgrade: u, x: baseX + cos(a) * ring, y: baseY + sin(a) * ring, level: level)
        }
    }

    var isFinished: Bool { isOver }
    var hasStarted: Bool { elapsed > 0 }
    var score: Int { wavesSurvived }
    var isHeroUp: Bool { respawnIn <= 0 }
    var isBetweenWaves: Bool { incoming.isEmpty && enemies.isEmpty }

    func level(_ u: Upgrade) -> Int { pads.first { $0.upgrade == u }?.level ?? 0 }
    func pad(_ u: Upgrade) -> Pad? { pads.first { $0.upgrade == u } }

    // MARK: - Tuning

    var heroLevel: Int { level(.hero) }
    var heroMaxHP: Double { 60 + 18 * Double(heroLevel) }
    var heroSpeed: Double { 44 + 5 * Double(heroLevel) }
    var heroRange: Double { 40 + 2 * Double(heroLevel) }
    var heroDamage: Double { 6 * (1 + 0.35 * Double(heroLevel)) }
    var heroInterval: Double { 0.55 * pow(0.9, Double(heroLevel)) }
    var baseMaxHP: Double { 150 + 100 * Double(level(.walls)) }

    /// Gold to reach the next level, or nil at the top.
    func cost(_ u: Upgrade) -> Int? {
        let l = level(u)
        guard l < Self.maxLevel else { return nil }
        let start: Double = switch u {
        case .archers: 20
        case .catapult: 35
        case .frost: 30
        case .walls: 25
        case .hero: 25
        }
        return Int((start * pow(1.65, Double(l))).rounded())
    }

    private var hpScale: Double {
        let d: Double = switch difficulty {
        case .easy: 0.75
        case .medium: 1
        case .hard: 1.2
        }
        return d * (1 + 0.16 * Double(wave - 1))
    }

    private var countScale: Double {
        switch difficulty {
        case .easy: 0.8
        case .medium: 1
        case .hard: 1.15
        }
    }

    /// Gold for beating wave `n`, paid straight into the purse.
    func waveBonus(_ n: Int) -> Int { 5 + 2 * n }

    /// Which enemies wave `n` sends.
    func roster(wave n: Int) -> [EnemyKind] {
        var kinds: [EnemyKind] = []
        kinds += Array(repeating: .raider, count: Int((Double(3 + 2 * n) * countScale).rounded()))
        if n >= 3 { kinds += Array(repeating: .runner, count: Int((Double(n) * countScale).rounded())) }
        if n >= 4 { kinds += Array(repeating: .brute, count: Int((Double(n / 3) * countScale).rounded())) }
        if n % 5 == 0 { kinds.append(.warlord) }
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
        events += runWaves(dt)
        moveHero(dt)
        events += fund(dt)
        moveEnemies(dt)
        events += attack(dt)
        events += heroShoots(dt)
        towerShoots(dt)
        events += moveProjectiles(dt)
        collect(dt)
        if baseHP <= 0 {
            baseHP = 0
            isOver = true
        }
        return events
    }

    private mutating func runWaves(_ dt: Double) -> [Event] {
        var events: [Event] = []
        if incoming.isEmpty && enemies.isEmpty {
            if wave > wavesSurvived {
                wavesSurvived = wave
                gold += waveBonus(wave)
                nextWaveIn = Self.waveBreak
                events.append(.waveCleared(wave))
            }
            nextWaveIn -= dt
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
            spawn(next.kind)
        }
        return events
    }

    private mutating func spawn(_ kind: EnemyKind) {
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
        enemies.append(Enemy(id: nextID, kind: kind, x: x, y: y, hp: hp, maxHP: hp))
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
            // Ride around the Base's walls, not through them.
            let dx = heroX - Self.baseX, dy = heroY - Self.baseY
            let d = hypot(dx, dy)
            let wall = Self.baseRadius + 2.5
            if d < wall {
                let k = d > 0.01 ? wall / d : 1
                heroX = Self.baseX + (d > 0.01 ? dx : 0) * k
                heroY = Self.baseY + (d > 0.01 ? dy : wall) * (d > 0.01 ? k : 1)
            }
        }
        if hypot(heroX - Self.baseX, heroY - Self.baseY) < Self.homeRadius {
            heroHP = min(heroMaxHP, heroHP + 6 * dt)
        }
    }

    /// Standing on a Pad pours gold into it, faster for pricier levels.
    private mutating func fund(_ dt: Double) -> [Event] {
        guard isHeroUp, gold > 0 else { return [] }
        guard let i = pads.firstIndex(where: { hypot($0.x - heroX, $0.y - heroY) < Self.padRadius }),
              let cost = cost(pads[i].upgrade) else { return [] }
        let rate = max(25, Double(cost) / 1.5)
        let pour = min(gold, cost - pads[i].paid, max(1, Int((rate * dt).rounded())))
        gold -= pour
        pads[i].paid += pour
        guard pads[i].paid >= cost else { return [] }
        pads[i].paid = 0
        pads[i].level += 1
        let u = pads[i].upgrade
        switch u {
        case .walls: baseHP = baseMaxHP
        case .hero: heroHP = heroMaxHP
        default: break
        }
        return [.levelUp(u, pads[i].level)]
    }

    private func frostRadius() -> Double { 26 + 6 * Double(level(.frost)) }

    private mutating func moveEnemies(_ dt: Double) {
        let frost = level(.frost)
        let frostR = frostRadius()
        for i in enemies.indices {
            var e = enemies[i]
            if frost > 0, hypot(e.x - Self.baseX, e.y - Self.baseY) < frostR { e.chilled = 0.5 }
            e.chilled = max(0, e.chilled - dt)
            let slow = e.chilled > 0 ? 1 - min(0.6, 0.25 + 0.06 * Double(frost)) : 1
            let (tx, ty, reach) = target(for: e)
            let dx = tx - e.x, dy = ty - e.y
            let d = hypot(dx, dy)
            if d > reach {
                let step = min(d - reach, e.kind.speed * slow * dt)
                e.x += dx / d * step
                e.y += dy / d * step
            }
            enemies[i] = e
        }
    }

    /// Enemies go for the Hero if it's close, else for the Base.
    private func target(for e: Enemy) -> (Double, Double, Double) {
        if isHeroUp, hypot(heroX - e.x, heroY - e.y) < 14 + e.kind.radius {
            return (heroX, heroY, e.kind.radius + 2)
        }
        return (Self.baseX, Self.baseY, Self.baseRadius + e.kind.radius)
    }

    private mutating func attack(_ dt: Double) -> [Event] {
        var events: [Event] = []
        var baseDamage = 0.0
        for e in enemies {
            let (tx, ty, reach) = target(for: e)
            guard hypot(tx - e.x, ty - e.y) <= reach + 0.5 else { continue }
            if tx == Self.baseX && ty == Self.baseY {
                baseDamage += e.kind.dps * dt
            } else if isHeroUp {
                heroHP -= e.kind.dps * dt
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
            events.append(.heroDown)
        }
        return events
    }

    private func nearestEnemy(toX x: Double, y: Double, within range: Double) -> Enemy? {
        var best: Enemy?
        var bestD = range
        for e in enemies where e.hp > 0 {
            let d = hypot(e.x - x, e.y - y)
            if d < bestD {
                bestD = d
                best = e
            }
        }
        return best
    }

    private mutating func heroShoots(_ dt: Double) -> [Event] {
        heroCooldown = max(0, heroCooldown - dt)
        guard isHeroUp, heroCooldown <= 0,
              let target = nearestEnemy(toX: heroX, y: heroY, within: heroRange) else { return [] }
        heroCooldown = heroInterval
        projectiles.append(Projectile(kind: .arrow, x: heroX, y: heroY, targetID: target.id,
                                      tx: target.x, ty: target.y, damage: heroDamage))
        return []
    }

    private mutating func towerShoots(_ dt: Double) {
        let archers = level(.archers)
        archerCooldown = max(0, archerCooldown - dt)
        if archers > 0, archerCooldown <= 0,
           let t = nearestEnemy(toX: Self.baseX, y: Self.baseY, within: 48 + 4 * Double(archers)) {
            archerCooldown = 0.9 * pow(0.88, Double(archers - 1))
            projectiles.append(Projectile(kind: .towerArrow, x: Self.baseX, y: Self.baseY - 6, targetID: t.id,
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
        for e in enemies where e.hp <= 0 {
            kills += 1
            nextID += 1
            pickups.append(Pickup(id: nextID, x: e.x, y: e.y, value: e.kind.bounty))
        }
        enemies.removeAll { $0.hp <= 0 }
        return events
    }

    /// Gold drifts to a nearby Hero and is picked up on touch.
    private mutating func collect(_ dt: Double) {
        guard isHeroUp else { return }
        var kept: [Pickup] = []
        for var p in pickups {
            let dx = heroX - p.x, dy = heroY - p.y
            let d = hypot(dx, dy)
            if d < 3.5 {
                gold += p.value
                continue
            }
            if d < 14 {
                let step = min(d, 70 * dt)
                p.x += dx / d * step
                p.y += dy / d * step
            }
            kept.append(p)
        }
        pickups = kept
    }

    // MARK: - Test setup

    mutating func place(_ enemy: Enemy) { enemies.append(enemy) }
    mutating func setHero(x: Double, y: Double) { heroX = x; heroY = y }
    mutating func addGold(_ n: Int) { gold += n }
    mutating func skipToWave() { nextWaveIn = 0 }
}

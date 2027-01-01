import Foundation

/// Arena Draft's rules: a climb past ten Rivals to the Champion, one Match
/// each. Each Round both sides draft cards (pick one of two), then the two
/// Armies fight on their own. Losing a Round costs a heart; a Match ends when
/// a side has none left, and losing one ends the climb. Pure and seeded, so a
/// battle plays out the same way every time.
struct ArenaDraftEngine: RunEngine, Equatable {
    /// Goes up when the rules change enough that old Bests no longer compare.
    static let rules = 2
    static let width = 100.0
    static let height = 160.0
    static let roundLimit = 45.0
    static let step = 1.0 / 30
    /// The pause before a battle starts, when "Round N" shows.
    static let countdown = 1.5

    // MARK: - Units

    enum UnitKind: Int, Codable, CaseIterable, Sendable {
        case footman, hound, archer, shieldbearer, bomber, rider, healer, giant

        struct Stats {
            let hp: Double
            /// Damage per attack; for Healers, health mended per heal.
            let damage: Double
            let interval: Double
            /// How far past touching it reaches.
            let reach: Double
            let speed: Double
            let radius: Double
            /// How many come on one card.
            let perCard: Int
        }

        var stats: Stats {
            switch self {
            case .footman: Stats(hp: 70, damage: 9, interval: 1.0, reach: 1, speed: 10, radius: 2.2, perCard: 4)
            case .hound: Stats(hp: 26, damage: 6, interval: 0.6, reach: 0.8, speed: 18, radius: 1.7, perCard: 6)
            case .archer: Stats(hp: 28, damage: 8, interval: 1.3, reach: 38, speed: 9, radius: 2.0, perCard: 3)
            case .shieldbearer: Stats(hp: 150, damage: 6, interval: 1.3, reach: 1, speed: 7, radius: 2.7, perCard: 3)
            case .bomber: Stats(hp: 35, damage: 50, interval: 0, reach: 1, speed: 12, radius: 2.0, perCard: 2)
            case .rider: Stats(hp: 80, damage: 12, interval: 0.9, reach: 1, speed: 20, radius: 2.7, perCard: 2)
            case .healer: Stats(hp: 30, damage: 9, interval: 1.0, reach: 24, speed: 9, radius: 2.0, perCard: 2)
            case .giant: Stats(hp: 480, damage: 28, interval: 1.7, reach: 1.5, speed: 6, radius: 4.5, perCard: 1)
            }
        }

        var name: String {
            switch self {
            case .footman: "Footmen"
            case .hound: "Hounds"
            case .archer: "Archers"
            case .shieldbearer: "Shieldbearers"
            case .bomber: "Bombers"
            case .rider: "Riders"
            case .healer: "Healers"
            case .giant: "Giant"
            }
        }

        var isFront: Bool { [.footman, .shieldbearer, .giant, .hound].contains(self) }
        var isBack: Bool { self == .archer || self == .healer }

        /// How well this kind does against another, 0…1. Hard Rivals draft by it.
        func counters(_ other: UnitKind) -> Double {
            switch (self, other) {
            case (.hound, .archer), (.hound, .healer): 1
            case (.archer, .giant): 1
            case (.archer, .footman): 0.6
            case (.archer, .rider): 0.4
            case (.shieldbearer, .archer): 1
            case (.shieldbearer, .hound): 0.5
            case (.bomber, .hound): 1
            case (.bomber, .footman): 0.7
            case (.bomber, .archer): 0.5
            case (.rider, .archer), (.rider, .healer): 1
            case (.rider, .bomber): 0.6
            case (.giant, .footman): 1
            case (.giant, .hound): 0.7
            case (.giant, .shieldbearer): 0.6
            case (.footman, .rider): 0.7
            case (.footman, .bomber): 0.6
            case (.footman, .hound): 0.4
            default: 0
            }
        }
    }

    /// One draft card.
    enum Card: Codable, Equatable, Sendable {
        case units(UnitKind, Int)
        /// +40% health for every unit of a kind.
        case tougher(UnitKind)
        /// +35% damage (or healing) for every unit of a kind.
        case stronger(UnitKind)

        var kind: UnitKind {
            switch self {
            case .units(let k, _), .tougher(let k), .stronger(let k): k
            }
        }

        var isUpgrade: Bool { if case .units = self { false } else { true } }
    }

    static let maxUpgrade = 3

    /// What a side has drafted.
    struct Army: Codable, Equatable, Sendable {
        var counts = Array(repeating: 0, count: UnitKind.allCases.count)
        var tough = Array(repeating: 0, count: UnitKind.allCases.count)
        var strong = Array(repeating: 0, count: UnitKind.allCases.count)
        /// Scales every unit's health: how the difficulty sizes a Rival.
        var vigor = 1.0

        func count(_ k: UnitKind) -> Int { counts[k.rawValue] }
        var total: Int { counts.reduce(0, +) }

        mutating func apply(_ card: Card) {
            switch card {
            case .units(let k, let n): counts[k.rawValue] += n
            case .tougher(let k): tough[k.rawValue] = min(maxUpgrade, tough[k.rawValue] + 1)
            case .stronger(let k): strong[k.rawValue] = min(maxUpgrade, strong[k.rawValue] + 1)
            }
        }

        func maxHP(_ k: UnitKind) -> Double { k.stats.hp * (1 + 0.4 * Double(tough[k.rawValue])) * vigor }
        func power(_ k: UnitKind) -> Double { 1 + 0.35 * Double(strong[k.rawValue]) }

        /// How many cards' worth of a kind, so armies of any size compare.
        func cards(_ k: UnitKind) -> Double { Double(count(k)) / Double(k.stats.perCard) }
        var totalCards: Double { UnitKind.allCases.map(cards).reduce(0, +) }
    }

    // MARK: - Rivals

    /// Someone to beat: a name, an army they're fond of, and how well they draft.
    struct Rival: Equatable, Sendable {
        enum Draft: Sendable {
            /// Any card will do.
            case loose
            /// Keeps an army that works together.
            case sensible
            /// Also picks what beats yours.
            case sharp
        }
        let name: String
        let style: String
        let favorites: [UnitKind]
        let draft: Draft
    }

    static let rivals = [
        Rival(name: "Pip", style: "First day on the job", favorites: [.footman], draft: .loose),
        Rival(name: "Bramble", style: "Lets the hounds out", favorites: [.hound], draft: .loose),
        Rival(name: "Sir Tumble", style: "Hides behind shields", favorites: [.shieldbearer, .footman], draft: .loose),
        Rival(name: "Fennel", style: "Makes it rain arrows", favorites: [.archer, .shieldbearer], draft: .sensible),
        Rival(name: "Old Marrow", style: "Patches everyone up", favorites: [.healer, .footman], draft: .sensible),
        Rival(name: "Sparks", style: "Short fuse", favorites: [.bomber, .hound], draft: .sensible),
        Rival(name: "Lady Canter", style: "Always charges first", favorites: [.rider], draft: .sensible),
        Rival(name: "Boulder", style: "Bigger is better", favorites: [.giant, .healer], draft: .sensible),
        Rival(name: "The Magpie", style: "Takes what beats you", favorites: [], draft: .sharp),
        Rival(name: "Iron Wren", style: "Shields, arrows, no mistakes", favorites: [.shieldbearer, .archer, .giant], draft: .sharp),
        Rival(name: "Queen Aurel", style: "The Champion", favorites: [], draft: .sharp),
    ]

    static func rival(_ match: Int) -> Rival { rivals[(match - 1) % rivals.count] }
    static func isChampion(_ match: Int) -> Bool { match % rivals.count == 0 }
    /// Most Matches are best of three Rounds; the Champion takes three wins.
    static func hearts(_ match: Int) -> Int { isChampion(match) ? 3 : 2 }

    // MARK: - Battle

    enum Side: Int, Codable, Sendable {
        case player, rival
        var other: Side { self == .player ? .rival : .player }
    }

    struct Fighter: Codable, Equatable, Sendable, Identifiable {
        let id: Int
        let kind: UnitKind
        let side: Side
        var x: Double
        var y: Double
        var hp: Double
        let maxHP: Double
        let power: Double
        var cooldown = 0.0
    }

    struct Arrow: Codable, Equatable, Sendable {
        var x: Double
        var y: Double
        var dx = 0.0
        var dy = 0.0
        let target: Int
        let damage: Double
    }

    /// A burst to draw: a Bomber going off or a Giant's slam.
    struct Blast: Codable, Equatable, Sendable {
        let x: Double
        let y: Double
        let radius: Double
        var age = 0.0
    }

    enum RoundResult: String, Codable, Sendable { case won, lost, draw }

    struct Battle: Codable, Equatable, Sendable {
        var fighters: [Fighter]
        var arrows: [Arrow] = []
        var blasts: [Blast] = []
        /// Seconds since the fight began; negative during the countdown.
        var time = -countdown
        var nextID: Int
        var result: RoundResult?

        func alive(_ side: Side) -> Int { fighters.filter { $0.side == side }.count }
        func health(_ side: Side) -> Double { fighters.filter { $0.side == side }.map(\.hp).reduce(0, +) }
    }

    // MARK: - State

    enum Phase: String, Codable, Sendable {
        /// Picking what to train after beating a Rival.
        case training
        case drafting, battle, roundOver, runOver
    }

    private(set) var rng: SeededGenerator
    /// The score.
    private(set) var matchesWon = 0
    private(set) var match = 1
    private(set) var round = 1
    private(set) var playerHearts = hearts(1)
    private(set) var rivalHearts = hearts(1)
    /// Upgrades that stay for the whole climb: every Match starts with them.
    private(set) var training = Army()
    private(set) var player = Army()
    /// The Rival's Army as the player can see it: this Round's picks join it
    /// when the battle starts.
    private(set) var rival = Army()
    private(set) var rivalPicks: [Card] = []
    private(set) var offer: [Card] = []
    private(set) var picksLeft = 0
    private(set) var picksThisRound = 0
    private(set) var phase = Phase.drafting
    private(set) var battle: Battle?
    private(set) var lastResult: RoundResult?
    private var clock = 0.0

    init(seed: UInt64 = .random(in: .min ... .max)) {
        rng = SeededGenerator(seed: seed)
        startDraft()
    }

    var score: Int { matchesWon }
    var isFinished: Bool { phase == .runOver }
    func restarted() -> Self { Self() }
    var opponent: Rival { Self.rival(match) }
    /// The Champion is beaten, and tougher versions of everyone come next.
    var hasWonTheClimb: Bool { matchesWon >= Self.rivals.count }
    var hasStarted: Bool { match > 1 || round > 1 || picksLeft < picksThisRound }
    /// The Match just ended with the Rival out of hearts.
    var matchWon: Bool { phase == .roundOver && rivalHearts == 0 }

    // MARK: - Drafting

    /// Three picks in a Match's first Round, two after; the side that lost
    /// the last Round gets one more, to catch up.
    static func picks(round: Int, lostLast: Bool) -> Int { (round == 1 ? 3 : 2) + (lostLast ? 1 : 0) }

    private mutating func startDraft(after last: RoundResult? = nil) {
        phase = .drafting
        battle = nil
        picksThisRound = Self.picks(round: round, lostLast: last == .lost)
        picksLeft = picksThisRound
        rival.vigor = rivalVigor
        // The Rival drafts this Round's picks now; they stay hidden.
        var planned = rival
        rivalPicks = []
        for _ in 0..<Self.picks(round: round, lostLast: last == .won) {
            let card = rivalChoice(rivalOffer(planned), own: planned)
            planned.apply(card)
            rivalPicks.append(card)
        }
        offer = makeOffer(for: player)
    }

    /// Two different cards. About one in four is an upgrade for a kind the
    /// army already has; a Rival's favorites come up more often.
    private mutating func makeOffer(for army: Army, favorites: [UnitKind] = []) -> [Card] {
        var cards: [Card] = []
        while cards.count < 2 {
            let upgradable = UnitKind.allCases.filter {
                army.count($0) > 0 && (army.tough[$0.rawValue] < Self.maxUpgrade || army.strong[$0.rawValue] < Self.maxUpgrade)
            }
            let card: Card
            if !upgradable.isEmpty, Double.random(in: 0..<1, using: &rng) < 0.25 {
                let k = upgradable.randomElement(using: &rng)!
                if army.tough[k.rawValue] >= Self.maxUpgrade {
                    card = .stronger(k)
                } else if army.strong[k.rawValue] >= Self.maxUpgrade {
                    card = .tougher(k)
                } else {
                    card = Bool.random(using: &rng) ? .tougher(k) : .stronger(k)
                }
            } else {
                let pool = !favorites.isEmpty && Double.random(in: 0..<1, using: &rng) < 0.6 ? favorites : UnitKind.allCases
                let k = pool.randomElement(using: &rng)!
                card = .units(k, k.stats.perCard)
            }
            if !cards.contains(card) { cards.append(card) }
        }
        return cards
    }

    /// The health of the Rival's units against the player's: each Rival's are
    /// hardier than the last's.
    var rivalVigor: Double { 0.34 * pow(1.13, Double(match - 1)) }

    private mutating func rivalOffer(_ army: Army) -> [Card] {
        makeOffer(for: army, favorites: opponent.favorites)
    }

    private mutating func rivalChoice(_ offer: [Card], own: Army) -> Card {
        switch opponent.draft {
        case .loose: offer.randomElement(using: &rng)!
        case .sensible: Self.bestCard(offer, own: own, against: nil)
        case .sharp: Self.bestCard(offer, own: own, against: player)
        }
    }

    /// The sensible pick: keep a front line, back it with range, and, given
    /// an enemy, draft what beats it.
    static func bestCard(_ offer: [Card], own: Army, against enemy: Army?) -> Card {
        offer.max { value($0, own: own, against: enemy) < value($1, own: own, against: enemy) }!
    }

    static func value(_ card: Card, own: Army, against enemy: Army?) -> Double {
        let k = card.kind
        var v: Double
        if card.isUpgrade {
            v = 0.4 * own.cards(k)
        } else {
            v = 1
            let total = max(own.totalCards, 1)
            let front = UnitKind.allCases.filter(\.isFront).map(own.cards).reduce(0, +) / total
            if k.isFront && front < 0.45 { v += 0.4 }
            if k.isBack && front >= 0.45 { v += 0.3 }
            if k == .healer && own.cards(.healer) >= 2 { v -= 0.6 }
        }
        if let enemy, enemy.totalCards > 0 {
            let counter = UnitKind.allCases.map { enemy.cards($0) * k.counters($0) }.reduce(0, +) / enemy.totalCards
            v += card.isUpgrade ? counter * 0.4 * own.cards(k) : counter
        }
        return v
    }

    enum DraftError: Error { case notDrafting, noSuchCard }

    mutating func pick(_ index: Int) throws {
        guard phase == .drafting || phase == .training else { throw DraftError.notDrafting }
        guard offer.indices.contains(index) else { throw DraftError.noSuchCard }
        if phase == .training {
            training.apply(offer[index])
            startMatch()
            return
        }
        player.apply(offer[index])
        picksLeft -= 1
        if picksLeft > 0 {
            offer = makeOffer(for: player)
        } else {
            offer = []
            for card in rivalPicks { rival.apply(card) }
            rivalPicks = []
            startBattle()
        }
    }

    private mutating func startBattle() {
        var id = 0
        let fighters = Self.formation(player, side: .player, firstID: &id) + Self.formation(rival, side: .rival, firstID: &id)
        battle = Battle(fighters: fighters, nextID: id)
        clock = 0
        phase = .battle
    }

    /// Moves on from a finished Round: the next Round's draft, or what to
    /// train before the next Rival when the Match was won.
    mutating func proceed() {
        guard phase == .roundOver else { return }
        guard rivalHearts == 0 else {
            round += 1
            let last = lastResult
            lastResult = nil
            startDraft(after: last)
            return
        }
        match += 1
        battle = nil
        player = training
        rival = Army()
        lastResult = nil
        offer = trainingOffer()
        if offer.isEmpty { startMatch() } else { phase = .training }
    }

    /// Three upgrades for different kinds, out of those with room to grow.
    private mutating func trainingOffer() -> [Card] {
        UnitKind.allCases.filter { training.tough[$0.rawValue] < Self.maxUpgrade || training.strong[$0.rawValue] < Self.maxUpgrade }
            .shuffled(using: &rng).prefix(3).map { k in
                if training.tough[k.rawValue] >= Self.maxUpgrade { return .stronger(k) }
                if training.strong[k.rawValue] >= Self.maxUpgrade { return .tougher(k) }
                return Bool.random(using: &rng) ? .tougher(k) : .stronger(k)
            }
    }

    private mutating func startMatch() {
        round = 1
        playerHearts = Self.hearts(match)
        rivalHearts = Self.hearts(match)
        player = training
        rival = Army()
        startDraft()
    }

    // MARK: - Formation

    /// Lines an army up on its half: the front line, the archers and healers
    /// behind, and the Riders and Bombers on the wings.
    static func formation(_ army: Army, side: Side, firstID id: inout Int) -> [Fighter] {
        var out: [Fighter] = []
        func add(_ k: UnitKind, _ x: Double, _ y: Double) {
            let yy = side == .player ? y : height - y
            let hp = army.maxHP(k)
            out.append(Fighter(id: id, kind: k, side: side, x: x, y: min(max(yy, 3), height - 3), hp: hp, maxHP: hp, power: army.power(k)))
            id += 1
        }
        var y = 116.0
        let order: [UnitKind] = [.giant, .shieldbearer, .footman, .hound, .archer, .healer]
        for k in order where army.count(k) > 0 {
            let gap = k.stats.radius * 2 + 1.4
            let perRow = Int(72 / gap) + 1
            var left = army.count(k)
            while left > 0 {
                let n = min(left, perRow)
                let row = Double(n - 1) * gap
                for i in 0..<n { add(k, 50 - row / 2 + Double(i) * gap, y) }
                left -= n
                y += gap
            }
        }
        var wing = 0
        for k in [UnitKind.rider, .bomber] {
            for _ in 0..<army.count(k) {
                let x = wing % 2 == 0 ? 7.0 : 93.0
                add(k, x, 116 + Double(wing / 2) * 6)
                wing += 1
            }
        }
        return out
    }

    // MARK: - Clock

    /// Runs the battle forward. Fixed steps keep it the same at any speed.
    mutating func tick(_ seconds: Double) {
        guard phase == .battle, battle != nil else { return }
        clock += seconds
        while clock >= Self.step, phase == .battle {
            clock -= Self.step
            stepBattle()
        }
    }

    private mutating func stepBattle() {
        guard var b = battle else { return }
        b.time += Self.step
        for i in b.blasts.indices { b.blasts[i].age += Self.step }
        b.blasts.removeAll { $0.age > 0.45 }
        if b.time > 0 {
            Self.act(&b)
            Self.fly(&b)
            Self.spread(&b)
            b.fighters.removeAll { $0.hp <= 0 }
        }
        let p = b.alive(.player), r = b.alive(.rival)
        if p == 0 || r == 0 || b.time >= Self.roundLimit {
            let result: RoundResult
            if p == 0 && r == 0 { result = .draw }
            else if p == 0 { result = .lost }
            else if r == 0 { result = .won }
            else {
                let ph = b.health(.player), rh = b.health(.rival)
                result = ph > rh ? .won : ph < rh ? .lost : .draw
            }
            b.result = result
            battle = b
            finishRound(result)
            return
        }
        battle = b
    }

    private mutating func finishRound(_ result: RoundResult) {
        lastResult = result
        switch result {
        case .won: rivalHearts -= 1
        case .lost: playerHearts -= 1
        case .draw: break
        }
        if playerHearts == 0 {
            phase = .runOver
        } else {
            if rivalHearts == 0 { matchesWon += 1 }
            phase = .roundOver
        }
    }

    static func dist(_ a: Fighter, _ b: Fighter) -> Double { hypot(a.x - b.x, a.y - b.y) }

    /// Every fighter picks a target, closes in and attacks.
    private static func act(_ b: inout Battle) {
        for i in b.fighters.indices where b.fighters[i].hp > 0 {
            let me = b.fighters[i]
            let s = me.kind.stats
            b.fighters[i].cooldown -= step
            let foes = b.fighters.indices.filter { b.fighters[$0].side != me.side && b.fighters[$0].hp > 0 }
            guard !foes.isEmpty else { continue }
            func nearest(_ among: [Int]) -> Int? { among.min { dist(me, b.fighters[$0]) < dist(me, b.fighters[$1]) } }
            var t = nearest(foes)!
            if me.kind == .rider, let soft = nearest(foes.filter { [.archer, .healer, .bomber].contains(b.fighters[$0].kind) }) {
                t = soft
            }
            let target = b.fighters[t]
            let d = dist(me, target)

            if me.kind == .healer {
                let fightingFriends = b.fighters.contains { $0.side == me.side && $0.kind != .healer && $0.hp > 0 }
                if fightingFriends {
                    // Keep back from the fight and mend the most hurt ally.
                    if d < 20 { move(&b.fighters[i], from: target, by: s.speed * step) }
                    else if d > 28 { move(&b.fighters[i], toward: target, by: s.speed * step) }
                    if b.fighters[i].cooldown <= 0,
                       let hurt = b.fighters.indices.filter({ b.fighters[$0].side == me.side && b.fighters[$0].hp > 0 && b.fighters[$0].hp < b.fighters[$0].maxHP && dist(me, b.fighters[$0]) <= s.reach })
                        .max(by: { b.fighters[$0].maxHP - b.fighters[$0].hp < b.fighters[$1].maxHP - b.fighters[$1].hp }) {
                        b.fighters[hurt].hp = min(b.fighters[hurt].maxHP, b.fighters[hurt].hp + s.damage * me.power)
                        b.fighters[i].cooldown = s.interval
                    }
                    continue
                }
                // Alone, a Healer swats at the enemy.
                if d > me.kind.stats.radius + target.kind.stats.radius + 1 {
                    move(&b.fighters[i], toward: target, by: s.speed * step)
                } else if b.fighters[i].cooldown <= 0 {
                    b.fighters[t].hp -= 3
                    b.fighters[i].cooldown = s.interval
                }
                continue
            }

            let reach = s.reach + s.radius + target.kind.stats.radius
            if d > reach {
                move(&b.fighters[i], toward: target, by: s.speed * step)
                continue
            }
            guard b.fighters[i].cooldown <= 0 else { continue }
            b.fighters[i].cooldown = s.interval
            let damage = s.damage * me.power
            switch me.kind {
            case .archer:
                b.arrows.append(Arrow(x: me.x, y: me.y, target: target.id, damage: damage))
            case .bomber:
                let radius = 9.0
                for j in b.fighters.indices where b.fighters[j].side != me.side && dist(me, b.fighters[j]) <= radius {
                    b.fighters[j].hp -= damage
                }
                b.fighters[i].hp = 0
                b.blasts.append(Blast(x: me.x, y: me.y, radius: radius))
            case .giant:
                b.fighters[t].hp -= damage
                for j in b.fighters.indices where j != t && b.fighters[j].side != me.side && dist(target, b.fighters[j]) <= 6 {
                    b.fighters[j].hp -= damage * 0.5
                    move(&b.fighters[j], from: me, by: 5)
                }
                move(&b.fighters[t], from: me, by: 5)
                b.blasts.append(Blast(x: target.x, y: target.y, radius: 6))
            default:
                b.fighters[t].hp -= damage
            }
        }
    }

    /// Arrows fly to their targets. Shieldbearers block most of an arrow.
    private static func fly(_ b: inout Battle) {
        let speed = 70.0 * step
        var keep: [Arrow] = []
        for var a in b.arrows {
            guard let t = b.fighters.firstIndex(where: { $0.id == a.target && $0.hp > 0 }) else { continue }
            let dx = b.fighters[t].x - a.x, dy = b.fighters[t].y - a.y
            let d = hypot(dx, dy)
            if d <= speed + 1 {
                b.fighters[t].hp -= b.fighters[t].kind == .shieldbearer ? a.damage * 0.3 : a.damage
                continue
            }
            a.dx = dx / d
            a.dy = dy / d
            a.x += a.dx * speed
            a.y += a.dy * speed
            keep.append(a)
        }
        b.arrows = keep
    }

    /// Pushes overlapping fighters apart and keeps them in the arena.
    private static func spread(_ b: inout Battle) {
        let n = b.fighters.count
        for i in 0..<n where b.fighters[i].hp > 0 {
            for j in (i + 1)..<max(n, i + 1) where b.fighters[j].hp > 0 {
                let ri = b.fighters[i].kind.stats.radius, rj = b.fighters[j].kind.stats.radius
                var dx = b.fighters[j].x - b.fighters[i].x
                var dy = b.fighters[j].y - b.fighters[i].y
                let d = hypot(dx, dy)
                let overlap = ri + rj - d
                guard overlap > 0 else { continue }
                if d < 0.001 {
                    let a = Double(b.fighters[i].id * 37 + b.fighters[j].id) * 0.7
                    dx = cos(a); dy = sin(a)
                } else {
                    dx /= d; dy /= d
                }
                // The bigger one gives way less.
                let wi = rj * rj / (ri * ri + rj * rj)
                let push = min(overlap, 2) * 0.5
                b.fighters[i].x -= dx * push * wi * 2
                b.fighters[i].y -= dy * push * wi * 2
                b.fighters[j].x += dx * push * (1 - wi) * 2
                b.fighters[j].y += dy * push * (1 - wi) * 2
            }
        }
        for i in b.fighters.indices {
            let r = b.fighters[i].kind.stats.radius
            b.fighters[i].x = min(max(b.fighters[i].x, r), width - r)
            b.fighters[i].y = min(max(b.fighters[i].y, r), height - r)
        }
    }

    private static func move(_ f: inout Fighter, toward t: Fighter, by step: Double) {
        let dx = t.x - f.x, dy = t.y - f.y
        let d = hypot(dx, dy)
        guard d > 0.001 else { return }
        let m = min(step, d)
        f.x += dx / d * m
        f.y += dy / d * m
    }

    private static func move(_ f: inout Fighter, from t: Fighter, by step: Double) {
        let dx = f.x - t.x, dy = f.y - t.y
        let d = hypot(dx, dy)
        guard d > 0.001 else { f.y += t.side == .player ? -step : step; return }
        f.x += dx / d * step
        f.y += dy / d * step
    }

    // MARK: - Testing

    #if DEBUG
    mutating func setArmies(player: Army, rival: Army) {
        self.player = player
        self.rival = rival
        rivalPicks = []
        offer = []
        startBattle()
    }
    #endif
}

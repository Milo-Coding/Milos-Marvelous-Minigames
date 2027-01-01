import Foundation
import Testing
@testable import MiloMinigames

/// A bot that spends on what's cheapest for its worth, gathers by day and
/// fights by night. Keeps both hero defense games' lengths sensible.
struct HeroDefenseBalanceTests {
    typealias Engine = HeroDefenseEngine

    struct Bot {
        var e: Engine
        var t = 0.0

        func far(_ x: Double, _ y: Double) -> Double { hypot(x - e.heroX, y - e.heroY) }
        func fromBase(_ x: Double, _ y: Double) -> Double { hypot(x - e.baseX, y - e.baseY) }

        mutating func go(_ x: Double, _ y: Double, stop: Double = 1) {
            var dx = x - e.heroX, dy = y - e.heroY
            let d = hypot(dx, dy)
            guard d >= stop else { return e.move(dx: 0, dy: 0) }
            // Around the Base, not into it.
            let bx = e.baseX - e.heroX, by = e.baseY - e.heroY
            if hypot(bx, by) < e.baseRadius + 8, dx * bx + dy * by > 0, d > 8 {
                let s = dx * by - dy * bx > 0 ? -1.0 : 1
                let (gx, gy) = (dx, dy)
                (dx, dy) = (-s * by, s * bx)
                if dx * gx + dy * gy < 0 { (dx, dy) = (-dx, -dy) }
            }
            let n = max(0.01, hypot(dx, dy))
            e.move(dx: dx / n, dy: dy / n)
        }

        func worth(_ p: Engine.Pad) -> Double {
            guard let price = e.price(p) else { return .infinity }
            let weight: Double = switch p.upgrade {
            case .base: 0.55
            case .mine: 0.7
            case .land, .hero: 0.8
            case .walls, .barricade, .camp: 1.3
            case .shelter: e.population >= e.room - 1 ? 0.5 : 3
            case .repair: e.baseHP < e.baseMaxHP * 0.6 ? 0.1 : .infinity
            default: 1
            }
            return Double(price.amount - p.paid) * weight
        }

        mutating func think() {
            var goal: Engine.Pad?
            for r in Engine.Resource.allCases {
                let keep = e.variant == .iceSurvive && r == .wood ? Int(e.burnRate * 30) : 0
                let best = e.pads.filter { e.price($0)?.resource == r }.min { worth($0) < worth($1) }
                if let best, worth(best) < .infinity, let price = e.price(best), e.banked(r) - keep >= price.amount - best.paid { goal = best }
            }
            let threats = e.enemies.filter { fromBase($0.x, $0.y) < 50 }.count
            let nearest = e.enemies.min { fromBase($0.x, $0.y) < fromBase($1.x, $1.y) }
            let loot = e.pickups.min { far($0.x, $0.y) < far($1.x, $1.y) }
            if e.heroHP < e.heroMaxHP * 0.4 {
                go(e.baseX, e.baseY + e.baseRadius + 6)
            } else if let goal, goal.side == nil || threats <= 4 {
                go(goal.x, goal.y)
            } else if e.variant == .bowRider {
                if let loot, far(loot.x, loot.y) < 120, e.enemies.allSatisfy({ far($0.x, $0.y) > 13 }) {
                    go(loot.x, loot.y, stop: 0.5)
                } else if let close = e.enemies.min(by: { far($0.x, $0.y) < far($1.x, $1.y) }), far(close.x, close.y) < 18 {
                    e.move(dx: (e.heroX - close.x) / 18, dy: (e.heroY - close.y) / 18)
                } else if let nearest {
                    go(nearest.x, nearest.y, stop: e.heroRange * 0.75)
                } else {
                    go(e.baseX, e.baseY + 24)
                }
            } else if e.carried >= e.stackSize || (e.isNight && e.carried > 5) {
                go(e.baseX, e.baseY + 16)
            } else if e.isNight {
                if let loot, far(loot.x, loot.y) < 20, fromBase(loot.x, loot.y) < 60 {
                    go(loot.x, loot.y, stop: 0.5)
                } else if let nearest, fromBase(nearest.x, nearest.y) < 60 {
                    go(nearest.x, nearest.y, stop: 4)
                } else {
                    go(e.baseX, e.baseY + 20)
                }
            } else if e.nextWaveIn < 14, e.survivors.contains(where: { $0.state == .following }) {
                go(e.baseX, e.baseY + 16)
            } else if e.nextWaveIn > 12, e.population < e.room,
                      let lost = e.survivors.filter({ $0.state == .lost }).min(by: { far($0.x, $0.y) < far($1.x, $1.y) }) {
                go(lost.x, lost.y, stop: 3)
            } else if let loot, far(loot.x, loot.y) < 70 {
                go(loot.x, loot.y, stop: 0.5)
            } else if let tree = e.trees.filter({ $0.wood > 0 }).min(by: { far($0.x, $0.y) < far($1.x, $1.y) }) {
                go(tree.x, tree.y, stop: 4.5)
            }
        }

        static func run(_ v: Engine.Variant, perks: Int, seed: UInt64) -> Int {
            var bot = Bot(e: Engine(variant: v, perks: Engine.upgrades(v).reduce(into: [:]) { $0[$1.id] = perks }, seed: seed))
            var n = 0
            while !bot.e.isOver, bot.t < 2400 {
                if n % 4 == 0 { bot.think() }
                bot.e.tick(1.0 / 20)
                bot.t += 1.0 / 20
                n += 1
            }
            return bot.e.wavesSurvived
        }
    }

    static func median(_ v: Engine.Variant, perks: Int) async -> Int {
        await withTaskGroup(of: Int.self) { group in
            for seed in 1...5 { group.addTask { Bot.run(v, perks: perks, seed: UInt64(seed)) } }
            return await group.reduce(into: []) { $0.append($1) }.sorted()[2]
        }
    }

    @Test(arguments: [Engine.Variant.bowRider, .iceSurvive])
    func runsEndInGoodTimeAndUpgradesCarryThemFurther(_ v: Engine.Variant) async {
        let plain = await Self.median(v, perks: 0), full = await Self.median(v, perks: 5)
        #expect((9...18).contains(plain))
        #expect(full >= plain + 2)
        #expect(full <= 28)
    }
}

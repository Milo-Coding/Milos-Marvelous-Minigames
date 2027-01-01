import Foundation
import Testing
@testable import MiloMinigames

struct SandFallTests {
    typealias Engine = SandFallEngine
    typealias Next = Engine.Next

    /// A full-width row of one color.
    static func row(_ color: Character) -> String { String(repeating: color, count: Engine.width) }

    static func count(_ e: Engine, color: UInt8) -> Int {
        e.grains.filter { Engine.color(of: $0) == color }.count
    }

    @Test func aRunUsesOnlyItsColors() {
        for n in Engine.colorChoices {
            let e = Engine(colors: n, seed: 9)
            #expect(Set(([e.active.color] + e.queue.map(\.color)).map(Int.init)).isSubset(of: Set(1...n)))
            #expect(e.bestKey == "\(n)")
            #expect(e.restarted().colors == n)
        }
    }

    @Test func aFasterStartPaysMore() {
        var slow = Engine(sand: [Self.row("1")], next: [Next(kind: .o, color: 2)])
        var fast = Engine(sand: [Self.row("1")], next: [Next(kind: .o, color: 2)], startLevel: 4)
        slow.settle()
        fast.settle()
        #expect(fast.score == 4 * slow.score)
    }

    @Test func everyBagHoldsAllSevenShapes() {
        let e = Engine(colors: 3, seed: 4)
        let seen = [e.active.kind] + e.queue.map(\.kind)
        #expect(Set(seen[0..<7]).count == 7)
    }

    @Test func aLandedPieceBecomesSandOfItsColor() {
        var e = Engine(sand: [], next: [Next(kind: .o, color: 2), Next(kind: .t, color: 1)])
        let clears = e.hardDrop()
        #expect(clears.isEmpty)
        #expect(e.locked == 1)
        let block = Engine.grainsPerCell * Engine.grainsPerCell
        #expect(Self.count(e, color: 2) == 4 * block)
        #expect(e.active.kind == .t)
        e.settle()
        #expect(Self.count(e, color: 2) == 4 * block)
        // The square slumps into a pile wider than it fell.
        let bottom = (Engine.height - 1) * Engine.width
        let width = (0..<Engine.width).filter { e.grains[bottom + $0] != 0 }.count
        #expect(width > 2 * Engine.grainsPerCell)
    }

    @Test func aGrainSlidesOffAnotherGrain() {
        var e = Engine(sand: ["1", "1"], next: [Next(kind: .o, color: 3)])
        e.settle()
        let bottom = (Engine.height - 1) * Engine.width
        #expect(e.grains[bottom] != 0 && e.grains[bottom + 1] != 0)
        #expect(e.grains[bottom - Engine.width] == 0)
    }

    @Test func aWallToWallBandClearsAndScoresItsGrains() {
        var e = Engine(sand: [Self.row("1"), Self.row("2")], next: [Next(kind: .o, color: 3)])
        let clears = e.settle()
        #expect(clears.count == 2)
        #expect(Self.count(e, color: 1) == 0 && Self.count(e, color: 2) == 0)
        #expect(e.bands == 2)
        // The second band in one landing is worth double.
        #expect(e.score == Engine.width * 1 + Engine.width * 2)
    }

    @Test func aBandThatMissesAWallStays() {
        let almost = String(repeating: "1", count: Engine.width - 1) + "2"
        var e = Engine(sand: [almost], next: [Next(kind: .o, color: 3)])
        let clears = e.settle()
        #expect(clears.isEmpty)
        #expect(Self.count(e, color: 1) == Engine.width - 1)
    }

    @Test func diagonalTouchesConnectABand() {
        // Two halves of color 1 that only touch corner to corner.
        let half = Engine.width / 2
        let top = String(repeating: "2", count: half) + String(repeating: "1", count: half)
        let bottom = String(repeating: "1", count: half) + String(repeating: "2", count: half)
        var e = Engine(sand: [top, bottom], next: [Next(kind: .o, color: 3)])
        let clears = e.settle()
        #expect(clears.contains { $0.color == 1 && $0.grains.count == Engine.width })
    }

    @Test func sandAboveAClearFallsIntoTheGap() {
        var e = Engine(sand: ["3", Self.row("1")], next: [Next(kind: .o, color: 2)])
        e.settle()
        let bottom = (Engine.height - 1) * Engine.width
        #expect(Engine.color(of: e.grains[bottom]) == 3)
    }

    @Test func chainsStartOverWhenTheNextPieceLands() {
        var e = Engine(sand: [Self.row("1")], next: [Next(kind: .o, color: 2), Next(kind: .t, color: 2)])
        e.settle()
        #expect(e.chain == 1)
        e.hardDrop()
        #expect(e.chain == 0)
    }

    @Test func piecesStayInsideTheWell() {
        var e = Engine(sand: [], next: [Next(kind: .o, color: 1)])
        for _ in 0..<10 { e.move(by: -1) }
        #expect(e.active.blocks.map(\.col).min() == 0)
        let moved = e.move(by: -1)
        #expect(!moved)
    }

    @Test func gravityPullsThePieceDownOverTime() {
        var e = Engine(sand: [], next: [Next(kind: .o, color: 1)])
        let start = e.active.y
        e.tick(Engine.fallInterval(level: 1) * 2 + 0.01)
        #expect(e.active.y == start + 2 * Engine.grainsPerCell)
    }

    @Test func aLandedPieceCrumblesAfterTheWait() {
        var e = Engine(sand: [], next: [Next(kind: .o, color: 1), Next(kind: .t, color: 2)])
        while e.softDrop() {}
        e.tick(Engine.lockDelay * 0.6)
        #expect(e.locked == 0)
        e.tick(Engine.lockDelay * 0.6)
        #expect(e.locked == 1)
    }

    @Test func thePieceRidesOnSand() {
        // A layer of sand on the floor holds the piece up.
        let layer = String(repeating: "2", count: Engine.width - 1) + "."
        var e = Engine(sand: [layer], next: [Next(kind: .o, color: 1)])
        while e.softDrop() {}
        let bottom = e.active.blocks.map { $0.y + Engine.grainsPerCell }.max()
        #expect(bottom == Engine.height - 1)
    }

    @Test func speedRisesEveryFiveBands() {
        var e = Engine(sand: (0..<5).map { _ in Self.row("1") }, next: [Next(kind: .o, color: 2)])
        #expect(e.level == 1)
        // Five rows of one color are one band, not five.
        e.settle()
        #expect(e.bands == 1)
        let rows = ["1", "2", "3", "4", "5"].map { Self.row(Character($0)) }
        var f = Engine(sand: rows, next: [Next(kind: .o, color: 2)])
        f.settle()
        #expect(f.bands == 5)
        #expect(f.level == 2)
        #expect(Engine.fallInterval(level: 2) < Engine.fallInterval(level: 1))
        #expect(Engine.fallInterval(level: 50) == 0.1)
    }

    @Test func theGameEndsWhenAPieceCannotAppear() {
        // Sand almost to the top, one grain short of the right wall so nothing clears.
        let rows = Array(repeating: String(repeating: "2", count: Engine.width - 1) + ".", count: Engine.height - 4)
        let e = Engine(sand: rows, next: [Next(kind: .o, color: 1)])
        #expect(e.isOver)
        #expect(!Engine(sand: [], next: [Next(kind: .o, color: 1)]).isOver)
    }

    @Test func resumesWithTheSameFuture() throws {
        var original = Engine(colors: 4, seed: 12)
        original.move(by: -2)
        original.hardDrop()
        original.tick(0.2)
        var restored = try JSONDecoder().decode(Engine.self, from: JSONEncoder().encode(original))
        #expect(restored == original)
        for _ in 0..<5 {
            original.hardDrop()
            restored.hardDrop()
            for _ in 0..<30 {
                original.tick(0.016)
                restored.tick(0.016)
            }
        }
        #expect(restored == original)
    }
}

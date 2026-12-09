import Foundation
import Testing
@testable import MiloMinigames

/// Dropping every piece straight down the middle shouldn't be a winning plan.
struct SandFallCenterDropTests {
    /// Plays up to `pieces` pieces without moving or turning any, letting the
    /// sand settle after each.
    static func centerDrop(_ difficulty: PuzzleDifficulty, seed: UInt64, pieces: Int = 200) -> SandFallEngine {
        var e = SandFallEngine(difficulty: difficulty, seed: seed)
        for _ in 0..<pieces where !e.isOver {
            e.hardDrop()
            e.settle()
        }
        return e
    }

    @Test func centerDroppingLosesOnHard() {
        for seed: UInt64 in [1, 2] {
            #expect(Self.centerDrop(.hard, seed: seed).isOver)
        }
    }

    /// Before the Well got smaller pieces and steeper sand, center drops
    /// cleared a band about every other piece on every difficulty.
    @Test(arguments: PuzzleDifficulty.allCases)
    func centerDroppingRarelyClearsABand(_ difficulty: PuzzleDifficulty) {
        let e = Self.centerDrop(difficulty, seed: 1)
        #expect(Double(e.bands) / Double(e.locked) < 0.2)
    }
}

struct SandFallRulesChangeTests {
    @Test func oldSavesDontLoad() throws {
        let e = SandFallEngine(difficulty: .easy, seed: 3)
        var json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(e)) as! [String: Any]
        json.removeValue(forKey: "rulesVersion")
        let old = try JSONSerialization.data(withJSONObject: json)
        #expect((try? JSONDecoder().decode(SandFallEngine.self, from: old)) == nil)
    }

    @Test func oldBestsAreClearedOnce() {
        let defaults = UserDefaults(suiteName: "SandFallRulesChangeTests")!
        defaults.removePersistentDomain(forName: "SandFallRulesChangeTests")
        let best = BestScores(defaults: defaults)
        best.record(500, for: "sandFall", .hard)
        best.resetIfRulesChanged(for: "sandFall", rules: 2)
        #expect(best.best(for: "sandFall", .hard) == 0)
        best.record(40, for: "sandFall", .hard)
        best.resetIfRulesChanged(for: "sandFall", rules: 2)
        #expect(best.best(for: "sandFall", .hard) == 40)
    }
}

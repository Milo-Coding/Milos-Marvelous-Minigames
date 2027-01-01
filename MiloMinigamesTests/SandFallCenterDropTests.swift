import Foundation
import Testing
@testable import MiloMinigames

/// Dropping every piece straight down the middle shouldn't be a winning plan.
struct SandFallCenterDropTests {
    /// Plays up to `pieces` pieces without moving or turning any, letting the
    /// sand settle after each.
    static func centerDrop(_ colors: Int, seed: UInt64, pieces: Int = 200) -> SandFallEngine {
        var e = SandFallEngine(colors: colors, seed: seed)
        for _ in 0..<pieces where !e.isOver {
            e.hardDrop()
            e.settle()
        }
        return e
    }

    @Test func centerDroppingLosesWithFiveColors() {
        for seed: UInt64 in [1, 2] {
            #expect(Self.centerDrop(5, seed: seed).isOver)
        }
    }

    /// Before the Well got smaller pieces and steeper sand, center drops
    /// cleared a band about every other piece with any number of colors.
    @Test(arguments: SandFallEngine.colorChoices)
    func centerDroppingRarelyClearsABand(_ colors: Int) {
        let e = Self.centerDrop(colors, seed: 1)
        #expect(Double(e.bands) / Double(e.locked) < 0.2)
    }
}

struct SandFallRulesChangeTests {
    @Test func oldSavesDontLoad() throws {
        let e = SandFallEngine(colors: 3, seed: 3)
        var json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(e)) as! [String: Any]
        json.removeValue(forKey: "colors")
        let old = try JSONSerialization.data(withJSONObject: json)
        #expect((try? JSONDecoder().decode(SandFallEngine.self, from: old)) == nil)
    }

    @Test func oldBestsAreClearedOnce() {
        let defaults = UserDefaults(suiteName: "SandFallRulesChangeTests")!
        defaults.removePersistentDomain(forName: "SandFallRulesChangeTests")
        let best = BestScores(defaults: defaults)
        best.record(500, for: "sandFall", "hard")
        best.resetIfRulesChanged(for: "sandFall", rules: 2)
        #expect(best.best(for: "sandFall", "hard") == 0)
        best.record(40, for: "sandFall", "hard")
        best.resetIfRulesChanged(for: "sandFall", rules: 2)
        #expect(best.best(for: "sandFall", "hard") == 40)
    }
}

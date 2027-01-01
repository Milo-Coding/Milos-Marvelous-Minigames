import Foundation

/// The highest score reached in each Minigame that is played for score. Most
/// keep one Best; a game may keep several under its own keys.
struct BestScores {
    /// The key of a game's only Best.
    static let run = "run"
    /// The keys from when every scored game had difficulties.
    static let oldKeys = ["easy", "medium", "hard"]

    let defaults: UserDefaults

    static var shared: BestScores { BestScores(defaults: .standard) }

    private func key(_ gameID: String, _ key: String) -> String { "\(gameID).best.\(key)" }

    func best(for gameID: String, _ key: String = run) -> Int {
        defaults.integer(forKey: self.key(gameID, key))
    }

    /// Records a finished run's score. Returns true when it beats the old Best.
    @discardableResult
    func record(_ score: Int, for gameID: String, _ key: String = run) -> Bool {
        guard score > best(for: gameID, key) else { return false }
        defaults.set(score, forKey: self.key(gameID, key))
        return true
    }

    /// For a game that dropped its difficulties: makes the highest of the old
    /// Bests that can still be compared its only Best, and removes the rest.
    func keepOne(for gameID: String, of difficulties: [String] = oldKeys) {
        record(difficulties.map { best(for: gameID, $0) }.max() ?? 0, for: gameID)
        clearOld(gameID)
    }

    private func clearOld(_ gameID: String) {
        for k in Self.oldKeys { defaults.removeObject(forKey: key(gameID, k)) }
    }

    /// Clears a Minigame's Bests once when its rules change enough that old
    /// scores can't be compared, e.g. `rules: 2` the first time a game runs
    /// with its second set of rules.
    func resetIfRulesChanged(for gameID: String, rules: Int) {
        let key = "\(gameID).bestRules"
        guard defaults.integer(forKey: key) < rules else { return }
        clearOld(gameID)
        defaults.set(rules, forKey: key)
    }
}

/// The shortest time, in seconds, for games played against the clock.
extension BestScores {
    private func timeKey(_ gameID: String, _ key: String) -> String { "\(gameID).fastest.\(key)" }

    func fastest(for gameID: String, _ key: String = run) -> Double? {
        defaults.object(forKey: timeKey(gameID, key)) as? Double
    }

    /// Records a finished game's time. Returns true when it beats the old one.
    @discardableResult
    func recordTime(_ seconds: Double, for gameID: String, _ key: String = run) -> Bool {
        if let old = fastest(for: gameID, key), old <= seconds { return false }
        defaults.set(seconds, forKey: timeKey(gameID, key))
        return true
    }
}

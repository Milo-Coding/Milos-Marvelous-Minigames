import Foundation

/// The shape every level game shares: a climb to about level 60, with a
/// Challenge every fifth level. Each game turns these numbers into its own
/// boards.
enum LevelCurve {
    /// Where difficulty stops climbing.
    static let top = 60

    static func isChallenge(_ level: Int) -> Bool { level > 0 && level % 5 == 0 }

    /// Level 0 stands for a game's Unlimited mode.
    static func name(_ level: Int) -> String {
        level == 0 ? "Unlimited" : isChallenge(level) ? "Challenge \(level)" : "Level \(level)"
    }

    /// How hard a level is, 0 (the first) to 1. It climbs faster early on.
    /// A Challenge jumps ahead, and the next level returns to the curve.
    static func difficulty(_ level: Int) -> Double {
        let t = min(1, Double(max(1, level) - 1) / Double(top - 1))
        return min(1, pow(t, 0.8) + (isChallenge(level) ? 0.15 : 0))
    }

    /// A whole number that goes from `a` to `b` as levels get harder.
    static func ramp(_ level: Int, from a: Int, to b: Int) -> Int {
        Int((Double(a) + Double(b - a) * difficulty(level)).rounded())
    }

    /// The same level of the same game always deals the same board.
    static func seed(_ level: Int, gameID: String) -> UInt64 {
        // FNV-1a. Swift's own hashes change from launch to launch.
        "\(gameID)#\(level)".utf8.reduce(0xCBF2_9CE4_8422_2325) { ($0 ^ UInt64($1)) &* 0x100_0000_01B3 }
    }
}

/// Which levels of a game are done, with how many stars, and how often the
/// newest one has been lost.
struct LevelProgress: Codable, Equatable, Sendable {
    static let triesBeforeSkip = 3

    /// Best stars per passed level; 0 means it was skipped.
    private(set) var stars: [Int: Int] = [:]
    /// Losses on the newest level.
    private(set) var losses = 0

    /// The newest level open to play.
    var newest: Int { (stars.keys.max() ?? 0) + 1 }
    var totalStars: Int { stars.values.reduce(0, +) }
    var canSkip: Bool { losses >= Self.triesBeforeSkip }

    func isOpen(_ level: Int) -> Bool { (1...newest).contains(level) }

    mutating func win(_ level: Int, stars n: Int) {
        guard isOpen(level) else { return }
        if level == newest { losses = 0 }
        stars[level] = max(stars[level] ?? 0, min(3, max(1, n)))
    }

    /// Only losses on the newest level count toward skipping it.
    mutating func lose(_ level: Int) {
        if level == newest { losses += 1 }
    }

    mutating func skip() {
        guard canSkip else { return }
        stars[newest] = 0
        losses = 0
    }
}

/// Keeps each game's `LevelProgress`, apart from its Save: clearing Saves
/// never touches it.
struct LevelStore {
    let defaults: UserDefaults
    static var shared: LevelStore { LevelStore(defaults: .standard) }

    private func key(_ gameID: String) -> String { "\(gameID).levels" }

    func progress(for gameID: String) -> LevelProgress {
        defaults.data(forKey: key(gameID)).flatMap { try? JSONDecoder().decode(LevelProgress.self, from: $0) } ?? LevelProgress()
    }

    /// Changes the stored progress and returns the result.
    @discardableResult
    func update(_ gameID: String, _ change: (inout LevelProgress) -> Void) -> LevelProgress {
        var p = progress(for: gameID)
        change(&p)
        if let data = try? JSONEncoder().encode(p) { defaults.set(data, forKey: key(gameID)) }
        return p
    }
}

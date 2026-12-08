import Foundation

/// The highest score reached per Minigame and difficulty, for the scored
/// Minigames (Grid Blast, Stack Fall, Sand Fall, Gate Rush…).
struct BestScores {
    let defaults: UserDefaults

    static var shared: BestScores { BestScores(defaults: .standard) }

    private func key(_ gameID: String, _ difficulty: PuzzleDifficulty) -> String {
        "\(gameID).best.\(difficulty.rawValue)"
    }

    func best(for gameID: String, _ difficulty: PuzzleDifficulty) -> Int {
        defaults.integer(forKey: key(gameID, difficulty))
    }

    /// Records a finished game's score. Returns true when it beats the old Best.
    @discardableResult
    func record(_ score: Int, for gameID: String, _ difficulty: PuzzleDifficulty) -> Bool {
        guard score > best(for: gameID, difficulty) else { return false }
        defaults.set(score, forKey: key(gameID, difficulty))
        return true
    }
}

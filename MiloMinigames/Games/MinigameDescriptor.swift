import SwiftUI

/// How a game plugs into the library. Register new games in `GameRegistry`
/// only; the library menu never needs editing.
@MainActor
protocol MinigameDescriptor: Identifiable where ID == String {
    var id: String { get }
    var title: String { get }
    /// A few words for the library card until there is progress to show.
    var tagline: String { get }
    /// How far the player has come, for the library card, or nil if the game
    /// has nothing to show yet.
    var progress: String? { get }
    func makeView() -> AnyView
}

extension MinigameDescriptor {
    var progress: String? { nil }

    /// For games with a Best: the highest of those under `keys`.
    func bestProgress(_ unit: String? = nil, keys: [String] = [BestScores.run] + PuzzleDifficulty.allCases.map(\.rawValue)) -> String? {
        let best = keys.map { BestScores.shared.best(for: id, $0) }.max() ?? 0
        guard best > 0 else { return nil }
        return "Best " + (unit.map { plural(best, $0) } ?? best.formatted())
    }

    /// For board games: wins on the strongest AI Level beaten so far.
    var recordProgress: String? {
        for level in AILevel.allCases.reversed() {
            let won = RecordStore.shared.record(for: id, level).won
            if won > 0 { return "\(level.title): \(won) won" }
        }
        return nil
    }

    /// For level games: the newest level and the stars so far.
    var levelProgress: String? {
        let p = LevelStore.shared.progress(for: id)
        return p.newest > 1 ? "Level \(p.newest) · \(p.totalStars) ★" : nil
    }
}

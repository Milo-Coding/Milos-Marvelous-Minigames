import Foundation

/// Easy, Medium or Hard for the puzzle Minigames, which play seeded boards
/// that are always solvable.
enum PuzzleDifficulty: String, CaseIterable, Codable, Sendable, Identifiable {
    case easy, medium, hard
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
}

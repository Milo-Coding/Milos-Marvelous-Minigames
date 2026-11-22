import Foundation

/// The single place games are registered. Order here is the order in the
/// library. Planned for v1: Sudoku, then MatchThree, then DotsAndBoxes.
@MainActor
enum GameRegistry {
    static let all: [any MinigameDescriptor] = [SudokuDescriptor(), MatchThreeDescriptor(), DotsAndBoxesDescriptor()]
}

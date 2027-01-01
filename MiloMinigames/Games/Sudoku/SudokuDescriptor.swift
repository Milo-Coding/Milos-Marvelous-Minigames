import SwiftUI

struct SudokuDescriptor: MinigameDescriptor {
    let id = SudokuGame.gameID
    let title = "Sudoku"
    let tagline = "Nine of everything"

    /// The fastest time on the hardest difficulty solved.
    var progress: String? {
        for d in SudokuDifficulty.allCases.reversed() {
            if let time = BestScores.shared.fastest(for: id, d.rawValue) { return "\(d.title) \(clockText(time))" }
        }
        return nil
    }

    func makeView() -> AnyView { AnyView(SudokuView()) }
}

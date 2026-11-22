import SwiftUI

struct SudokuDescriptor: MinigameDescriptor {
    let id = SudokuGame.gameID
    let title = "Sudoku"
    let iconSystemName = "square.grid.3x3"
    var difficultyOptions: [String] { SudokuDifficulty.allCases.map(\.title) }

    func makeView() -> AnyView { AnyView(SudokuView()) }
}

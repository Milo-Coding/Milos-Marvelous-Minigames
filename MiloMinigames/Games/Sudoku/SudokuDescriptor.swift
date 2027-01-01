import SwiftUI

struct SudokuDescriptor: MinigameDescriptor {
    let id = SudokuGame.gameID
    let title = "Sudoku"
    let tagline = "Nine of everything"

    func makeView() -> AnyView { AnyView(SudokuView()) }
}

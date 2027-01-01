import SwiftUI

struct TicTacToeDescriptor: MinigameDescriptor {
    let id = TicTacToeView.gameID
    let title = "Tic Tac Toe"
    let tagline = "Three in a row"

    var progress: String? { recordProgress }

    func makeView() -> AnyView { AnyView(TicTacToeView()) }
}

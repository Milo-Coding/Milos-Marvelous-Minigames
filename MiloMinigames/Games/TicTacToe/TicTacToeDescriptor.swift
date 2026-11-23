import SwiftUI

struct TicTacToeDescriptor: MinigameDescriptor {
    let id = TicTacToeView.gameID
    let title = "Tic Tac Toe"
    let iconSystemName = "number"
    var difficultyOptions: [String] { AILevel.allCases.map(\.title) }

    func makeView() -> AnyView { AnyView(TicTacToeView()) }
}

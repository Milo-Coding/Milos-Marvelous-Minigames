import SwiftUI

struct WordGuessDescriptor: MinigameDescriptor {
    let id = WordGuessGame.gameID
    let title = "Word Guess"
    let iconSystemName = "character.textbox"
    var difficultyOptions: [String] { PuzzleDifficulty.allCases.map(\.title) }

    func makeView() -> AnyView { AnyView(WordGuessView()) }
}

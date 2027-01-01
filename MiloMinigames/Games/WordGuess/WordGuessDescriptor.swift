import SwiftUI

struct WordGuessDescriptor: MinigameDescriptor {
    let id = WordGuessGame.gameID
    let title = "Word Guess"
    let tagline = "Six tries, one word"

    func makeView() -> AnyView { AnyView(WordGuessView()) }
}

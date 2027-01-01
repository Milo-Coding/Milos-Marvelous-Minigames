import SwiftUI

struct WordGuessDescriptor: MinigameDescriptor {
    let id = WordGuessGame.gameID
    let title = "Word Guess"
    let tagline = "Six tries, one word"

    var progress: String? {
        let longest = WordGuessEngine.lengths.map { WordGuessStatsStore.shared.stats($0).longestWinRun }.max() ?? 0
        return longest > 0 ? "Longest Win Run \(longest)" : nil
    }

    func makeView() -> AnyView { AnyView(WordGuessView()) }
}

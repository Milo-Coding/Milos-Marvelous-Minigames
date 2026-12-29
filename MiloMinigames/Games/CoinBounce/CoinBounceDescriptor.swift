import SwiftUI

struct CoinBounceDescriptor: MinigameDescriptor {
    let id = CoinBounceGame.gameID
    let title = "Coin Bounce"
    let iconSystemName = "centsign.circle"
    var difficultyOptions: [String] { PuzzleDifficulty.allCases.map(\.title) }

    func makeView() -> AnyView { AnyView(CoinBounceView()) }
}

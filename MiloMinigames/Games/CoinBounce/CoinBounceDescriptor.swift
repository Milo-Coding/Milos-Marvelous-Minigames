import SwiftUI

struct CoinBounceDescriptor: MinigameDescriptor {
    let id = CoinBounceGame.gameID
    let title = "Coin Bounce"
    let tagline = "Bounce to a fortune"

    func makeView() -> AnyView { AnyView(CoinBounceView()) }
}

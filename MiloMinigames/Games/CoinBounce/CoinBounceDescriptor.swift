import SwiftUI

struct CoinBounceDescriptor: MinigameDescriptor {
    let id = "coinBounce"
    let title = "Coin Bounce"
    let tagline = "Bounce to a million"

    var progress: String? { BestScores.shared.fastest(for: id).map { "Best \(clockText($0))" } }

    func makeView() -> AnyView { AnyView(CoinBounceView()) }
}

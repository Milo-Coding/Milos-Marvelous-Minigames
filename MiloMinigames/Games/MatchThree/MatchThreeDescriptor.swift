import SwiftUI

struct MatchThreeDescriptor: MinigameDescriptor {
    let id = MatchThreeGame.gameID
    let title = "Match Three"
    let tagline = "Swap, match, cascade"
    var progress: String? { levelProgress }

    func makeView() -> AnyView { AnyView(MatchThreeView()) }
}

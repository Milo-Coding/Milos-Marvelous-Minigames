import SwiftUI

struct MatchThreeDescriptor: MinigameDescriptor {
    let id = MatchThreeGame.gameID
    let title = "Match Three"
    let tagline = "Swap, match, cascade"

    func makeView() -> AnyView { AnyView(MatchThreeView()) }
}

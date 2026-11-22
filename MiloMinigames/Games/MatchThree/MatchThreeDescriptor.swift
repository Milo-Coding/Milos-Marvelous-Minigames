import SwiftUI

struct MatchThreeDescriptor: MinigameDescriptor {
    let id = MatchThreeGame.gameID
    let title = "Match Three"
    let iconSystemName = "circle.hexagongrid.fill"
    var difficultyOptions: [String] { MatchThreeDifficulty.allCases.map(\.title) }

    func makeView() -> AnyView { AnyView(MatchThreeView()) }
}

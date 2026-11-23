import SwiftUI

struct GrillSortDescriptor: MinigameDescriptor {
    let id = GrillSortGame.gameID
    let title = "Grill Sort"
    let iconSystemName = "flame.fill"
    var difficultyOptions: [String] { PuzzleDifficulty.allCases.map(\.title) }

    func makeView() -> AnyView { AnyView(GrillSortView()) }
}

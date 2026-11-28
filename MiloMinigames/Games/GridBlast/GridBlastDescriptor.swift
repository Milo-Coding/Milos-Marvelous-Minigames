import SwiftUI

struct GridBlastDescriptor: MinigameDescriptor {
    let id = GridBlastGame.gameID
    let title = "Grid Blast"
    let iconSystemName = "square.grid.3x3.fill"
    var difficultyOptions: [String] { PuzzleDifficulty.allCases.map(\.title) }

    func makeView() -> AnyView { AnyView(GridBlastView()) }
}

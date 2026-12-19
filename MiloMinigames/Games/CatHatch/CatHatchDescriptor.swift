import SwiftUI

struct CatHatchDescriptor: MinigameDescriptor {
    let id = CatHatchGame.gameID
    let title = "Cat Hatch"
    let iconSystemName = "cat.fill"
    var difficultyOptions: [String] { PuzzleDifficulty.allCases.map(\.title) }

    func makeView() -> AnyView { AnyView(CatHatchView()) }
}

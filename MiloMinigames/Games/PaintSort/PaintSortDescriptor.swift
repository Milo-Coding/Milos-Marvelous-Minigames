import SwiftUI

struct PaintSortDescriptor: MinigameDescriptor {
    let id = PaintSortGame.gameID
    let title = "Paint Sort"
    let iconSystemName = "testtube.2"
    var difficultyOptions: [String] { PuzzleDifficulty.allCases.map(\.title) }

    func makeView() -> AnyView { AnyView(PaintSortView()) }
}

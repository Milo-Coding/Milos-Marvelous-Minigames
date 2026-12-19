import SwiftUI

struct RollingFortDescriptor: MinigameDescriptor {
    let id = RollingFortGame.gameID
    let title = "Rolling Fort"
    let iconSystemName = "building.columns.fill"
    var difficultyOptions: [String] { PuzzleDifficulty.allCases.map(\.title) }

    func makeView() -> AnyView { AnyView(RollingFortView()) }
}

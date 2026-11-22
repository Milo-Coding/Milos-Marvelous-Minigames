import SwiftUI

struct DotsAndBoxesDescriptor: MinigameDescriptor {
    let id = DotsAndBoxesGame.gameID
    let title = "Dots and Boxes"
    let iconSystemName = "square.dashed"
    var difficultyOptions: [String] { DotsAndBoxesAILevel.allCases.map(\.title) }

    func makeView() -> AnyView { AnyView(DotsAndBoxesView()) }
}

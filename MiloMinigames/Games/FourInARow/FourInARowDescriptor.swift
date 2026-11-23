import SwiftUI

struct FourInARowDescriptor: MinigameDescriptor {
    let id = FourInARowView.gameID
    let title = "Four in a Row"
    let iconSystemName = "circle.grid.3x3.fill"
    var difficultyOptions: [String] { AILevel.allCases.map(\.title) }

    func makeView() -> AnyView { AnyView(FourInARowView()) }
}

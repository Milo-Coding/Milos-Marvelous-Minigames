import SwiftUI

struct MillsDescriptor: MinigameDescriptor {
    let id = MillsView.gameID
    let title = "Mills"
    let iconSystemName = "squareshape.split.3x3"
    var difficultyOptions: [String] { AILevel.allCases.map(\.title) }

    func makeView() -> AnyView { AnyView(MillsView()) }
}

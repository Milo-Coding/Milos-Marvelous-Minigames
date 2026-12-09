import SwiftUI

struct GateRushDescriptor: MinigameDescriptor {
    let id = GateRushGame.gameID
    let title = "Gate Rush"
    let iconSystemName = "figure.run"
    var difficultyOptions: [String] { PuzzleDifficulty.allCases.map(\.title) }

    func makeView() -> AnyView { AnyView(GateRushView()) }
}

import SwiftUI

struct RushRescueDescriptor: MinigameDescriptor {
    let id = RushRescueGame.gameID
    let title = "Rush Rescue"
    let iconSystemName = "bus.fill"
    var difficultyOptions: [String] { PuzzleDifficulty.allCases.map(\.title) }

    func makeView() -> AnyView { AnyView(RushRescueView()) }
}

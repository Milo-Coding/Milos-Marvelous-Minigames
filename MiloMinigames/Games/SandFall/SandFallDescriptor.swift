import SwiftUI

struct SandFallDescriptor: MinigameDescriptor {
    let id = SandFallGame.gameID
    let title = "Sand Fall"
    let iconSystemName = "hourglass.bottomhalf.filled"
    var difficultyOptions: [String] { PuzzleDifficulty.allCases.map(\.title) }

    func makeView() -> AnyView { AnyView(SandFallView()) }
}

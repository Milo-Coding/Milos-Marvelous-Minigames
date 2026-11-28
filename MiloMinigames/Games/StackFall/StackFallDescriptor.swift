import SwiftUI

struct StackFallDescriptor: MinigameDescriptor {
    let id = StackFallGame.gameID
    let title = "Stack Fall"
    let iconSystemName = "square.stack.3d.down.forward.fill"
    var difficultyOptions: [String] { PuzzleDifficulty.allCases.map(\.title) }

    func makeView() -> AnyView { AnyView(StackFallView()) }
}

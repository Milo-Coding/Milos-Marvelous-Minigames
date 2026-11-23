import SwiftUI

struct AntArtDescriptor: MinigameDescriptor {
    let id = AntArtGame.gameID
    let title = "Ant Art"
    let iconSystemName = "ant.fill"
    var difficultyOptions: [String] { PuzzleDifficulty.allCases.map(\.title) }

    func makeView() -> AnyView { AnyView(AntArtView()) }
}

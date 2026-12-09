import SwiftUI

struct ArenaDraftDescriptor: MinigameDescriptor {
    let id = ArenaDraftGame.gameID
    let title = "Arena Draft"
    let iconSystemName = "flag.2.crossed.fill"
    var difficultyOptions: [String] { PuzzleDifficulty.allCases.map(\.title) }

    func makeView() -> AnyView { AnyView(ArenaDraftView()) }
}

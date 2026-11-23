import SwiftUI

struct JamBusterDescriptor: MinigameDescriptor {
    let id = JamBusterGame.gameID
    let title = "Jam Buster"
    let iconSystemName = "car.fill"
    var difficultyOptions: [String] { PuzzleDifficulty.allCases.map(\.title) }

    func makeView() -> AnyView { AnyView(JamBusterView()) }
}

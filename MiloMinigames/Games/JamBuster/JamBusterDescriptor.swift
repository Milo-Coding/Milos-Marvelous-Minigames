import SwiftUI

struct JamBusterDescriptor: MinigameDescriptor {
    let id = JamBusterGame.gameID
    let title = "Jam Buster"
    let tagline = "Unjam the lot"
    var progress: String? { levelProgress }

    func makeView() -> AnyView { AnyView(JamBusterView()) }
}

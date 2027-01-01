import SwiftUI

struct AntArtDescriptor: MinigameDescriptor {
    let id = AntArtGame.gameID
    let title = "Ant Art"
    let tagline = "Peel pictures, ant by ant"
    var progress: String? { levelProgress }

    func makeView() -> AnyView { AnyView(AntArtView()) }
}

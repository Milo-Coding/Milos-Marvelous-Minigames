import SwiftUI

struct CatHatchDescriptor: MinigameDescriptor {
    let id = CatHatchGame.gameID
    let title = "Cat Hatch"
    let tagline = "Cats go home"
    var progress: String? { levelProgress }

    func makeView() -> AnyView { AnyView(CatHatchView()) }
}

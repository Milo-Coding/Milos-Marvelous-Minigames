import SwiftUI

struct CatHatchDescriptor: MinigameDescriptor {
    let id = CatHatchGame.gameID
    let title = "Cat Hatch"
    let tagline = "Cats go home"

    func makeView() -> AnyView { AnyView(CatHatchView()) }
}

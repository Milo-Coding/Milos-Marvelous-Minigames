import SwiftUI

struct GridBlastDescriptor: MinigameDescriptor {
    let id = GridBlastGame.gameID
    let title = "Grid Blast"
    let tagline = "Fit pieces, clear lines"
    var progress: String? { bestProgress() }

    func makeView() -> AnyView { AnyView(GridBlastView()) }
}

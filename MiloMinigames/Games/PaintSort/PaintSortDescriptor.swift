import SwiftUI

struct PaintSortDescriptor: MinigameDescriptor {
    let id = PaintSortGame.gameID
    let title = "Paint Sort"
    let tagline = "One color per vial"
    var progress: String? { levelProgress }

    func makeView() -> AnyView { AnyView(PaintSortView()) }
}

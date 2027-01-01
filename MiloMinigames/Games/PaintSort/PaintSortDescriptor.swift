import SwiftUI

struct PaintSortDescriptor: MinigameDescriptor {
    let id = PaintSortGame.gameID
    let title = "Paint Sort"
    let tagline = "One color per vial"

    func makeView() -> AnyView { AnyView(PaintSortView()) }
}

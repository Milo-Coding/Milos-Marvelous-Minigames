import SwiftUI

struct DotsAndBoxesDescriptor: MinigameDescriptor {
    let id = DotsAndBoxesGame.gameID
    let title = "Dots and Boxes"
    let tagline = "Close boxes, go again"

    func makeView() -> AnyView { AnyView(DotsAndBoxesView()) }
}

import SwiftUI

struct DotsAndBoxesDescriptor: MinigameDescriptor {
    let id = DotsAndBoxesView.gameID
    let title = "Dots and Boxes"
    let tagline = "Close boxes, go again"

    var progress: String? { recordProgress }

    func makeView() -> AnyView { AnyView(DotsAndBoxesView()) }
}

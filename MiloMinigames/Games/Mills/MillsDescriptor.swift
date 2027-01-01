import SwiftUI

struct MillsDescriptor: MinigameDescriptor {
    let id = MillsView.gameID
    let title = "Mills"
    let tagline = "Line up, take a piece"

    func makeView() -> AnyView { AnyView(MillsView()) }
}

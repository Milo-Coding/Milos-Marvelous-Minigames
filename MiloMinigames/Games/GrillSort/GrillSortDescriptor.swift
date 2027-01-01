import SwiftUI

struct GrillSortDescriptor: MinigameDescriptor {
    let id = GrillSortGame.gameID
    let title = "Grill Sort"
    let tagline = "Sort dinner in time"

    func makeView() -> AnyView { AnyView(GrillSortView()) }
}

import SwiftUI

struct RollingFortDescriptor: MinigameDescriptor {
    let id = RollingFortGame.gameID
    let title = "Rolling Fort"
    let tagline = "Build it, roll it"
    var progress: String? { bestProgress("meter") }

    func makeView() -> AnyView { AnyView(RollingFortView()) }
}

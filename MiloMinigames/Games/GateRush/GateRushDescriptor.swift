import SwiftUI

struct GateRushDescriptor: MinigameDescriptor {
    let id = "gateRush"
    let title = "Gate Rush"
    let tagline = "Grow the squad"
    var progress: String? { bestProgress() }

    func makeView() -> AnyView { AnyView(GateRushView()) }
}

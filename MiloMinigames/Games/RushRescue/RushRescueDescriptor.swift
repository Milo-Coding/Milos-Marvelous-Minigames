import SwiftUI

struct RushRescueDescriptor: MinigameDescriptor {
    let id = RushRescueGame.gameID
    let title = "Rush Rescue"
    let tagline = "Everyone on board"
    var progress: String? { levelProgress }

    func makeView() -> AnyView { AnyView(RushRescueView()) }
}

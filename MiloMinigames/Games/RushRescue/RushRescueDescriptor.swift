import SwiftUI

struct RushRescueDescriptor: MinigameDescriptor {
    let id = RushRescueGame.gameID
    let title = "Rush Rescue"
    let tagline = "Everyone on board"

    func makeView() -> AnyView { AnyView(RushRescueView()) }
}

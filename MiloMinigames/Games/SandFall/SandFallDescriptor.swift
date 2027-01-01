import SwiftUI

struct SandFallDescriptor: MinigameDescriptor {
    let id = SandFallGame.gameID
    let title = "Sand Fall"
    let tagline = "Blocks that crumble"
    var progress: String? { bestProgress() }

    func makeView() -> AnyView { AnyView(SandFallView()) }
}

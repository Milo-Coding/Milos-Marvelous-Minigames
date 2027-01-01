import SwiftUI

struct StackFallDescriptor: MinigameDescriptor {
    let id = StackFallGame.gameID
    let title = "Stack Fall"
    let tagline = "Stack tidy, fall fast"
    var progress: String? { bestProgress() }

    func makeView() -> AnyView { AnyView(StackFallView()) }
}

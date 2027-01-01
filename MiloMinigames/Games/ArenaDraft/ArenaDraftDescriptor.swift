import SwiftUI

struct ArenaDraftDescriptor: MinigameDescriptor {
    let id = ArenaDraftGame.gameID
    let title = "Arena Draft"
    let tagline = "Draft an army"
    var progress: String? { bestProgress("win") }

    func makeView() -> AnyView { AnyView(ArenaDraftView()) }
}

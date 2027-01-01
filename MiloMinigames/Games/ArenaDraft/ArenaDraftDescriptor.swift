import SwiftUI

struct ArenaDraftDescriptor: MinigameDescriptor {
    let id = "arenaDraft"
    let title = "Arena Draft"
    let tagline = "Climb to the Champion"
    var progress: String? { bestProgress("Rival") }

    func makeView() -> AnyView { AnyView(ArenaDraftView()) }
}

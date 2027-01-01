import SwiftUI

struct FourInARowDescriptor: MinigameDescriptor {
    let id = FourInARowView.gameID
    let title = "Four in a Row"
    let tagline = "Drop four in a line"

    var progress: String? { recordProgress }

    func makeView() -> AnyView { AnyView(FourInARowView()) }
}

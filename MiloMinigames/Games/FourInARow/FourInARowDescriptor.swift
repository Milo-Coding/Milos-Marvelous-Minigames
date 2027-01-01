import SwiftUI

struct FourInARowDescriptor: MinigameDescriptor {
    let id = FourInARowView.gameID
    let title = "Four in a Row"
    let tagline = "Drop four in a line"

    func makeView() -> AnyView { AnyView(FourInARowView()) }
}

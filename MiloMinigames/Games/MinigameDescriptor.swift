import SwiftUI

/// How a game plugs into the library. Register new games in `GameRegistry`
/// only; the library menu never needs editing.
@MainActor
protocol MinigameDescriptor: Identifiable where ID == String {
    var id: String { get }
    var title: String { get }
    /// SF Symbol name shown on the library card.
    var iconSystemName: String { get }
    var difficultyOptions: [String] { get }
    func makeView() -> AnyView
}

import SwiftUI

@main
struct MiloMinigamesApp: App {
    init() {
        SandFallGame.dropOutdatedResults()
        GateRushGame.dropOutdatedResults()
    }

    var body: some Scene {
        WindowGroup {
            #if DEBUG
            // `-open <gameID>` launches straight into one game, for checking it.
            if let id = UserDefaults.standard.string(forKey: "open"), let game = GameRegistry.all.first(where: { $0.id == id }) {
                NavigationStack { game.makeView() }
            } else {
                LibraryView()
            }
            #else
            LibraryView()
            #endif
        }
    }
}

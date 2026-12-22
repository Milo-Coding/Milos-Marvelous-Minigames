import SwiftUI

@main
struct MiloMinigamesApp: App {
    init() {
        SandFallGame.dropOutdatedResults()
        GateRushGame.dropOutdatedResults()
    }

    var body: some Scene {
        WindowGroup {
            LibraryView()
        }
    }
}

import SwiftUI

@main
struct MiloMinigamesApp: App {
    init() {
        SandFallGame.dropOutdatedResults()
    }

    var body: some Scene {
        WindowGroup {
            LibraryView()
        }
    }
}

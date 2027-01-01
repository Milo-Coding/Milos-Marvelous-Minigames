import SwiftUI

@main
struct MiloMinigamesApp: App {
    init() {
        // Games whose rules changed: see GAME_RULES.md, Fair resets.
        let best = BestScores.shared
        best.keepOne(for: StackFallGame.gameID)
        best.keepOne(for: GridBlastGame.gameID, of: ["medium"])
        for id in ["rollingFort", "bowRider", "iceSurvive"] { best.keepOne(for: id) }
        best.resetIfRulesChanged(for: SandFallGame.gameID, rules: SandFallEngine.rules)
        // Removes Saves that no longer load, so the Library doesn't offer them.
        _ = SaveStore.shared.load(SandFallEngine.self, for: SandFallGame.gameID)
        _ = SaveStore.shared.load(GridBlastEngine.self, for: GridBlastGame.gameID)
        _ = SaveStore.shared.load(RollingFortEngine.self, for: "rollingFort")
        _ = SaveStore.shared.load(HeroDefenseEngine.self, for: "bowRider")
        _ = SaveStore.shared.load(HeroDefenseEngine.self, for: "iceSurvive")
        _ = SaveStore.shared.load(GateRushEngine.self, for: "gateRush")
        best.resetIfRulesChanged(for: "arenaDraft", rules: ArenaDraftEngine.rules)
        best.resetIfRulesChanged(for: "gateRush", rules: GateRushEngine.rules)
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

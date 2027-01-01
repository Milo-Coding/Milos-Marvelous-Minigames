import SwiftUI

struct BowRiderDescriptor: MinigameDescriptor {
    static let gameID = "bowRider"
    let id = Self.gameID
    let title = "Bow Rider"
    let tagline = "Ride out, defend"
    var progress: String? { bestProgress("wave") }

    static let style = HeroDefenseStyle(
        gameID: gameID,
        variant: .bowRider,
        title: "Bow Rider",
        tint: Color(red: 0.20, green: 0.45, blue: 0.85),
        rules: """
            Your horse carries you; your archer shoots on its own. Drag anywhere to ride, and defend the Base in the middle.

            • Enemies drop gold when they fall. Ride over it, then stand on a pad to spend it on your archers, walls, hero and more.
            • Upgrade the Base from a Camp all the way to a Citadel. Each step gets stronger walls, opens new plots and lets everything else go up further.
            • Each step also lets you clear the fog from one of the four lands around home. A land has a gold mine that pays by itself and room for an archer camp, but it's one more way in for the enemy, and brings a few more of them.
            • Bowmen stop and shoot from a distance. Keep moving and their arrows miss. A Warlord comes every 5 waves.

            If your hero falls, it's back at the Base after 5 seconds. The run ends when the Base falls. Your score is waves survived, and every run earns Renown. Spend it in the Armory on upgrades that last for good. You can get all of it back at any time.
            """,
        currency: "Renown",
        currencyIcon: "rosette",
        shop: "Armory"
    )

    func makeView() -> AnyView { AnyView(HeroDefenseView(style: Self.style)) }
}

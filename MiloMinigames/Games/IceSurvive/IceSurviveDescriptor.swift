import SwiftUI

struct IceSurviveDescriptor: MinigameDescriptor {
    static let gameID = "iceSurvive"
    let id = Self.gameID
    let title = "Ice Survive"
    let tagline = "Last the winter"
    var progress: String? { bestProgress("night") }

    static let style = HeroDefenseStyle(
        gameID: gameID,
        variant: .iceSurvive,
        title: "Ice Survive",
        tint: Color(red: 0.16, green: 0.52, blue: 0.62),
        rules: """
            Keep the fire going and last through the winter nights. Drag anywhere to walk; your woodcutter swings at animals and chops trees on its own.

            • Wood and meat go on your back, which only holds so much. Walk home to put them in store, then stand on a pad to spend them.
            • The Furnace keeps a circle warm. Upgrade it to widen the circle and open new plots.
            • Survivors are lost in the snow. Walk up to one and lead them home. They staff your watchtowers, sawmills and hunter's huts, which work by themselves. Shelters make room for more people.
            • At night animals attack, and the Furnace burns wood. If you run out, the circle shrinks, and every building left in the cold stops. Out in the dark the cold hurts you too.
            • Animals stop to break walls. The Great Bear comes every 5 nights.

            If your hero falls, it loses what it carried and is back after 5 seconds. The run ends when the Furnace falls. Your score is nights survived, and every run earns Embers. Spend them in the Lodge on upgrades that last for good. You can get all of them back at any time.
            """,
        currency: "Embers",
        currencyIcon: "flame.fill",
        shop: "Lodge"
    )

    func makeView() -> AnyView { AnyView(HeroDefenseView(style: Self.style)) }
}

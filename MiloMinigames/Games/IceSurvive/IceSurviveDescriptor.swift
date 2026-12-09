import SwiftUI

struct IceSurviveDescriptor: MinigameDescriptor {
    static let gameID = "iceSurvive"
    let id = Self.gameID
    let title = "Ice Survive"
    let iconSystemName = "snowflake"
    var difficultyOptions: [String] { PuzzleDifficulty.allCases.map(\.title) }

    static let style = HeroDefenseStyle(
        gameID: gameID,
        variant: .iceSurvive,
        title: "Ice Survive",
        tint: Color(red: 0.16, green: 0.52, blue: 0.62),
        rules: "Survive the winter nights. Drag anywhere to walk; your woodcutter swings its ax on its own at animals next to it, and chops a tree when it stands beside one. Wood and the meat that wolves and bears drop go on your Stack, which only holds so much: walk it home into the Base's yard to bank it. By day a few wolves wander in; at nightfall a pack attacks the Base, and the night lasts until every attacker is beaten. Stand on a pad to spend: wood on the Spear Tower, the Base (a bigger Stack, more health and more Build Spots) and Walls on the Build Spots; meat on Spear Posts, your Hero and repairs, and each repair costs more than the last. Most things go up to level 10, the Base to 6, and a pad rests a moment after each level. A Hero that falls drops what it carried and is back at the Base after 5 seconds. Every fifth night the Great Bear comes. The game ends when the Base falls; your score is how many nights you survived. Every night's animals are tougher and hit harder than the last, and drop a little more meat. Harder difficulties bring more animals that toughen faster."
    )

    func makeView() -> AnyView { AnyView(HeroDefenseView(style: Self.style)) }
}

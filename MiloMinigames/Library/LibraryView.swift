import SwiftUI

/// Two-column grid of game cards, driven entirely by `GameRegistry`.
struct LibraryView: View {
    private let games = GameRegistry.all
    private let columns = [GridItem(.flexible()), GridItem(.flexible())]
    @State private var savedGameIDs: Set<String> = []
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        NavigationStack {
            ScrollView {
                if games.isEmpty {
                    ContentUnavailableView(
                        "No games yet",
                        systemImage: "gamecontroller",
                        description: Text("Games appear here once registered in GameRegistry.")
                    )
                } else {
                    LazyVGrid(columns: columns, spacing: 16) {
                        ForEach(games, id: \.id) { game in
                            NavigationLink {
                                game.makeView()
                            } label: {
                                GameCardView(
                                    title: game.title,
                                    iconSystemName: game.iconSystemName,
                                    hasSave: savedGameIDs.contains(game.id)
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding()
                }
            }
            .navigationTitle("Minigames")
            .onAppear(perform: refreshSaves)
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { refreshSaves() }
            }
        }
    }

    private func refreshSaves() {
        savedGameIDs = Set(games.map(\.id).filter { SaveStore.shared.hasSave(for: $0) })
    }
}

#Preview {
    LibraryView()
}

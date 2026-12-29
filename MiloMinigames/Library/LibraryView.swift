import SwiftUI

/// Two-column grid of game cards, driven entirely by `GameRegistry`.
struct LibraryView: View {
    private let games = GameRegistry.all
    private let columns = [GridItem(.flexible()), GridItem(.flexible())]
    @State private var savedGameIDs: Set<String> = []
    /// The game whose save is waiting on a delete confirmation.
    @State private var confirmDelete: (id: String, title: String)?
    @State private var confirmClearAll = false
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        NavigationStack {
            ScrollView {
                // Custom header so the long title shrinks to fit instead of truncating.
                Text("Milo's Marvelous Minigames")
                    .font(.largeTitle.bold())
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal)
                    .padding(.top, 8)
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
                            .modifier(DeleteSaveMenu(isEnabled: savedGameIDs.contains(game.id)) {
                                confirmDelete = (game.id, game.title)
                            })
                        }
                    }
                    .padding()
                    Button("Clear All Saves", systemImage: "trash", role: .destructive) { confirmClearAll = true }
                        .buttonStyle(.bordered)
                        .disabled(savedGameIDs.isEmpty)
                        .padding(.bottom)
                }
            }
            .navigationTitle("Milo's Marvelous Minigames")
            .toolbar(.hidden, for: .navigationBar)
            .alert(
                "Delete your \(confirmDelete?.title ?? "") game in progress?",
                isPresented: Binding(get: { confirmDelete != nil }, set: { if !$0 { confirmDelete = nil } }),
                presenting: confirmDelete
            ) { target in
                Button("Delete", role: .destructive) { deleteSave(target.id) }
                Button("Cancel", role: .cancel) {}
            } message: { _ in
                Text("This can't be undone.")
            }
            .alert("Clear all saves?", isPresented: $confirmClearAll) {
                Button("Clear All", role: .destructive, action: clearAllSaves)
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Every game in progress will be deleted. Best scores are kept. This can't be undone.")
            }
            .onAppear(perform: refreshSaves)
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { refreshSaves() }
            }
        }
    }

    private func deleteSave(_ gameID: String) {
        SaveStore.shared.delete(gameID)
        refreshSaves()
    }

    private func clearAllSaves() {
        savedGameIDs.forEach(SaveStore.shared.delete)
        refreshSaves()
    }

    private func refreshSaves() {
        savedGameIDs = Set(games.map(\.id).filter { SaveStore.shared.hasSave(for: $0) })
    }
}

/// Long-press menu offering to delete a game's save. Attached only when the
/// game has one, so cards without a save have no long-press menu at all.
private struct DeleteSaveMenu: ViewModifier {
    let isEnabled: Bool
    let onDelete: () -> Void

    func body(content: Content) -> some View {
        if isEnabled {
            content.contextMenu {
                Button("Delete Saved Game", systemImage: "trash", role: .destructive, action: onDelete)
            }
        } else {
            content
        }
    }
}

#Preview {
    LibraryView()
}

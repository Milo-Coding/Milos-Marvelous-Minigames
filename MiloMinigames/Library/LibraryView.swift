import SwiftUI

/// Two-column grid of game cards, driven entirely by `GameRegistry`.
struct LibraryView: View {
    private let games = GameRegistry.all
    private let columns = [GridItem(.flexible(), spacing: 16), GridItem(.flexible())]
    @State private var progress: [String: String] = [:]
    @State private var savedGameIDs: Set<String> = []
    /// The game whose save is waiting on a delete confirmation.
    @State private var confirmDelete: (id: String, title: String)?
    @State private var confirmClearAll = false
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        NavigationStack {
            ScrollView {
                header
                if games.isEmpty {
                    ContentUnavailableView(
                        "No games yet",
                        systemImage: "gamecontroller",
                        description: Text("Games appear here once registered in GameRegistry.")
                    )
                } else {
                    LazyVGrid(columns: columns, spacing: 20) {
                        ForEach(games, id: \.id) { game in
                            NavigationLink {
                                game.makeView()
                            } label: {
                                GameCardView(id: game.id, title: game.title, detail: progress[game.id] ?? game.tagline,
                                             hasSave: savedGameIDs.contains(game.id))
                            }
                            .buttonStyle(CardButtonStyle())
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
            .background { background }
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
                Text("Every game in progress will be deleted. Best scores, levels and stars are kept. This can't be undone.")
            }
            .onAppear(perform: refresh)
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { refresh() }
            }
        }
    }

    private var header: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: -4) {
                Text("Milo's Marvelous").font(.system(.title2, design: .rounded, weight: .bold)).foregroundStyle(.secondary)
                Text("Minigames")
                    .font(.system(size: 44, weight: .black, design: .rounded))
                    .foregroundStyle(LinearGradient(colors: [Color(red: 1, green: 0.24, blue: 0.65), Color(red: 0.48, green: 0.28, blue: 0.95)],
                                                    startPoint: .leading, endPoint: .trailing))
            }
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            Spacer()
            Group {
                ColorblindButton()
                SoundButton()
            }
            .labelStyle(.iconOnly)
            .font(.title3)
            .frame(width: 44, height: 44)
            .background(.regularMaterial, in: Circle())
        }
        .padding(.horizontal)
        .padding(.top, 8)
    }

    /// The app icon's purple, lightened for light mode.
    private var background: some View {
        LinearGradient(
            colors: colorScheme == .dark
                ? [Color(red: 0.16, green: 0.06, blue: 0.34), Color(red: 0.05, green: 0.02, blue: 0.13)]
                : [Color(red: 0.93, green: 0.88, blue: 1), Color(red: 0.98, green: 0.95, blue: 0.99)],
            startPoint: .top, endPoint: .bottom
        )
        .ignoresSafeArea()
    }

    private func deleteSave(_ gameID: String) {
        SaveStore.shared.delete(gameID)
        refresh()
    }

    private func clearAllSaves() {
        savedGameIDs.forEach(SaveStore.shared.delete)
        refresh()
    }

    private func refresh() {
        progress = Dictionary(uniqueKeysWithValues: games.compactMap { g in g.progress.map { (g.id, $0) } })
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

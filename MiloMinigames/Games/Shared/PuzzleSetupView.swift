import SwiftUI

/// The setup screen the puzzle Minigames share: resume a saved game, or
/// pick Easy/Medium/Hard and start. The difficulty is remembered per game.
struct PuzzleSetupView: View {
    let gameID: String
    let rules: String
    /// Describes the saved game, or nil when there isn't one.
    let savedSummary: String?
    let onResume: () -> Void
    let onStart: (PuzzleDifficulty) -> Void
    /// Starting now would throw away a saved game.
    var startNeedsConfirmation = false

    @AppStorage private var difficulty: PuzzleDifficulty
    @State private var confirm = false

    init(gameID: String, rules: String, savedSummary: String?, startNeedsConfirmation: Bool = false,
         onResume: @escaping () -> Void, onStart: @escaping (PuzzleDifficulty) -> Void) {
        self.gameID = gameID
        self.rules = rules
        self.savedSummary = savedSummary
        self.startNeedsConfirmation = startNeedsConfirmation
        self.onResume = onResume
        self.onStart = onStart
        _difficulty = AppStorage(wrappedValue: .easy, "\(gameID).difficulty")
    }

    var body: some View {
        Form {
            if let savedSummary {
                Section {
                    Button(action: onResume) {
                        VStack(alignment: .leading, spacing: 4) {
                            Label("Resume", systemImage: "play.fill").font(.headline)
                            Text(savedSummary).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            Section("Difficulty") {
                Picker("Difficulty", selection: $difficulty) {
                    ForEach(PuzzleDifficulty.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
            }
            Section {
                Button {
                    if startNeedsConfirmation { confirm = true } else { onStart(difficulty) }
                } label: {
                    Text(savedSummary == nil ? "Start" : "Start New Game")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                }
            } footer: {
                Text(rules)
            }
        }
        .confirmationDialog("Abandon saved game?", isPresented: $confirm, titleVisibility: .visible) {
            Button("Start New Game", role: .destructive) { onStart(difficulty) }
        }
    }
}

/// "4:05" for a countdown.
func clockText(_ seconds: Double) -> String {
    let s = Int(seconds.rounded(.up))
    return "\(s / 60):" + String(format: "%02d", s % 60)
}

import SwiftUI

/// One bevelled block, shared by Grid Blast and Stack Fall.
struct BlockCellView: View {
    let color: Color
    var size: CGFloat
    var opacity: Double = 1

    static let palette: [Color] = [
        Color(red: 0.96, green: 0.36, blue: 0.40), Color(red: 1.00, green: 0.62, blue: 0.22),
        Color(red: 0.99, green: 0.82, blue: 0.24), Color(red: 0.52, green: 0.84, blue: 0.30),
        Color(red: 0.20, green: 0.74, blue: 0.62), Color(red: 0.30, green: 0.70, blue: 0.98),
        Color(red: 0.38, green: 0.45, blue: 0.95), Color(red: 0.66, green: 0.44, blue: 0.95),
        Color(red: 0.95, green: 0.45, blue: 0.80), Color(red: 0.98, green: 0.52, blue: 0.30),
        Color(red: 0.36, green: 0.82, blue: 0.86), Color(red: 0.78, green: 0.62, blue: 0.98),
    ]

    static func color(_ index: Int) -> Color { palette[index % palette.count] }

    var body: some View {
        let radius = size * 0.18
        RoundedRectangle(cornerRadius: radius)
            .fill(color)
            .overlay {
                RoundedRectangle(cornerRadius: radius)
                    .fill(LinearGradient(colors: [.white.opacity(0.45), .clear, .black.opacity(0.22)],
                                         startPoint: .topLeading, endPoint: .bottomTrailing))
            }
            .overlay {
                RoundedRectangle(cornerRadius: radius * 0.6)
                    .fill(color)
                    .padding(size * 0.16)
            }
            .overlay {
                RoundedRectangle(cornerRadius: radius)
                    .strokeBorder(.black.opacity(0.15), lineWidth: max(0.5, size * 0.03))
            }
            .frame(width: size, height: size)
            .opacity(opacity)
    }
}

/// A burst of light where a block cleared: it swells and fades once.
struct BlockBurstView: View {
    let color: Color
    let size: CGFloat
    @State private var gone = false

    var body: some View {
        BlockCellView(color: color, size: size)
            .overlay { RoundedRectangle(cornerRadius: size * 0.18).fill(.white.opacity(gone ? 0 : 0.7)) }
            .scaleEffect(gone ? 1.5 : 1)
            .opacity(gone ? 0 : 1)
            .onAppear { withAnimation(.easeOut(duration: 0.4)) { gone = true } }
            .allowsHitTesting(false)
    }
}

/// The end-of-game card for the scored Minigames.
struct ScoreCardView: View {
    let title: String
    let score: Int
    let best: Int
    let isNewBest: Bool
    let detail: String
    let tint: Color
    let onPlayAgain: () -> Void
    let onBack: () -> Void

    var body: some View {
        VStack(spacing: 12) {
            Text(title).font(.largeTitle.bold())
            if isNewBest {
                Label("New Best!", systemImage: "star.fill")
                    .font(.headline)
                    .foregroundStyle(.yellow)
                    .padding(.horizontal, 12).padding(.vertical, 4)
                    .background(.yellow.opacity(0.18), in: Capsule())
            }
            Text("\(score)").font(.system(size: 48, weight: .heavy).monospacedDigit())
            Text("Best \(best) · \(detail)").foregroundStyle(.secondary)
            Button("Play Again", action: onPlayAgain)
                .buttonStyle(.borderedProminent)
                .tint(tint)
                .font(.headline)
            Button("Back to Library", action: onBack)
        }
        .padding(32)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 24))
        .shadow(radius: 20)
        .accessibilityElement(children: .combine)
    }
}

/// "Best — Easy 120 · Medium 0 · Hard 0", for a scored Minigame's setup screen.
@MainActor
func bestScoresLine(_ gameID: String) -> String {
    let best = BestScores.shared
    return "Best — " + PuzzleDifficulty.allCases.map { "\($0.title) \(best.best(for: gameID, $0))" }.joined(separator: " · ")
}

/// "1 row", "2 rows".
func plural(_ n: Int, _ one: String, _ many: String? = nil) -> String {
    "\(n) \(n == 1 ? one : many ?? one + "s")"
}

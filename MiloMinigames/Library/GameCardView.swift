import SwiftUI

/// One card in the library grid: the game's picture, its name and how far the
/// player has come, with a "Continue" badge while a game is in progress.
struct GameCardView: View {
    let id: String
    let title: String
    /// Progress, or the tagline before there is any.
    let detail: String
    var hasSave = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Loose files rather than an asset catalog, so one tool can write
            // the pictures for both apps.
            Color.clear
                .aspectRatio(4 / 3, contentMode: .fit)
                .overlay {
                    if let art = UIImage(named: "card-\(id).jpg") { Image(uiImage: art).resizable().scaledToFill() }
                }
                .clipped()
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.system(.headline, design: .rounded, weight: .bold))
                Text(detail)
                    .font(.system(.caption, design: .rounded, weight: .medium))
                    .foregroundStyle(.secondary)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 20))
        .overlay { RoundedRectangle(cornerRadius: 20).strokeBorder(.primary.opacity(0.08)) }
        .background { RoundedRectangle(cornerRadius: 20).fill(.black.opacity(0.22)).offset(y: 4) }
        .overlay(alignment: .topTrailing) {
            if hasSave {
                Label("Continue", systemImage: "play.fill")
                    .font(.system(.caption2, design: .rounded, weight: .heavy))
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(.green.darker(0.2), in: Capsule())
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.3), radius: 3, y: 1)
                    .padding(8)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue([hasSave ? "Game in progress" : nil, detail].compactMap { $0 }.joined(separator: ", "))
    }
}

/// Dips a card while it's pressed.
struct CardButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.95 : 1)
            .animation(.spring(duration: 0.2), value: configuration.isPressed)
            .onChange(of: configuration.isPressed) { _, pressed in if pressed { Sound.tap.play() } }
    }
}

#Preview {
    GameCardView(id: "sudoku", title: "Sudoku", detail: "Best 4:05", hasSave: true)
        .frame(width: 190)
        .padding()
}

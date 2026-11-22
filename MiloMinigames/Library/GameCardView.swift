import SwiftUI

/// One card in the library grid. Shows a "Continue" badge when the game has
/// a saved game in progress. (Best score is still to come.)
struct GameCardView: View {
    let title: String
    let iconSystemName: String
    var hasSave = false

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: iconSystemName)
                .font(.largeTitle)
                .accessibilityHidden(true)
            Text(title)
                .font(.headline)
        }
        .frame(maxWidth: .infinity, minHeight: 120)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 16))
        .overlay(alignment: .topTrailing) {
            if hasSave {
                Text("Continue")
                    .font(.caption2.bold())
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(.green, in: Capsule())
                    .foregroundStyle(.white)
                    .padding(8)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(hasSave ? "\(title), game in progress" : title)
    }
}

#Preview {
    GameCardView(title: "Sudoku", iconSystemName: "square.grid.3x3", hasSave: true)
        .padding()
}

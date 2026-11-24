import SwiftUI

struct FourInARowView: View {
    static let gameID = "fourInARow"

    var body: some View {
        TwoPlayerGameView(
            title: "Four in a Row",
            rules: "Take turns dropping a disc into a column. It falls to the lowest open space. Four in a row — across, down, or diagonal — wins.",
            session: TwoPlayerSession<FourInARowEngine>(gameID: Self.gameID) { engine, level, seed in
                FourInARowAI.move(in: engine, level: level, seed: seed)
            },
            makeEngine: { FourInARowEngine() },
            progress: { "\($0.discCount) discs played" },
            flipsBoard: false,
            marker: { _, color in Circle().fill(color.gradient) },
            board: { session, engine in FourInARowBoardView(session: session, engine: engine) }
        )
    }
}

struct FourInARowBoardView: View {
    let session: TwoPlayerSession<FourInARowEngine>
    let engine: FourInARowEngine

    private typealias E = FourInARowEngine

    var body: some View {
        GeometryReader { geo in
            let s = min(geo.size.width / CGFloat(E.columns), geo.size.height / CGFloat(E.rows))
            HStack(spacing: 0) {
                ForEach(0..<E.columns, id: \.self) { col in
                    column(col, s: s)
                }
            }
            .padding(s * 0.08)
            .background(RoundedRectangle(cornerRadius: s * 0.3).fill(Color.indigo.gradient))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .aspectRatio(CGFloat(E.columns) / CGFloat(E.rows), contentMode: .fit)
        .sensoryFeedback(.impact(weight: .medium), trigger: engine.lastCell)
        .sensoryFeedback(.success, trigger: engine.winningCells != nil)
    }

    private func column(_ col: Int, s: CGFloat) -> some View {
        let canDrop = session.canHumanMove && engine.landingRow(col) != nil
        return VStack(spacing: 0) {
            ForEach(0..<E.rows, id: \.self) { row in
                slot(E.index(row: row, col: col), s: s * 0.84)
                    .frame(width: s * 0.84, height: s * 0.84)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { _ = session.play(col) }
        .allowsHitTesting(canDrop)
        .accessibilityElement()
        .accessibilityLabel("Column \(col + 1), \(E.rows - (engine.landingRow(col).map { $0 + 1 } ?? 0)) of \(E.rows) filled")
        .accessibilityAddTraits(canDrop ? .isButton : [])
    }

    private func slot(_ cell: Int, s: CGFloat) -> some View {
        let seat = engine.cells[cell]
        let winning = engine.winningCells?.contains(cell) == true
        return ZStack {
            Circle().fill(Color(.systemBackground))
            if let seat {
                let color = PlayerColors.of(player: session.player(ofSeat: seat))
                Circle()
                    .fill(color.gradient)
                    .overlay {
                        if winning {
                            Circle().strokeBorder(.white, lineWidth: s * 0.1).padding(s * 0.18)
                        }
                    }
                    .shadow(color: winning ? color : .clear, radius: 6)
                    // Drops in from above the board.
                    .transition(.offset(y: -s * CGFloat(cell / E.columns + 1)).combined(with: .opacity))
            }
        }
        .padding(s * 0.06)
        .animation(.easeIn(duration: 0.22 + 0.04 * Double(cell / E.columns)), value: seat)
    }
}

#Preview {
    NavigationStack { FourInARowView() }
}

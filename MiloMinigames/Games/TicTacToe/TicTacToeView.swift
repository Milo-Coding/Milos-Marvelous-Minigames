import SwiftUI

struct TicTacToeView: View {
    static let gameID = "ticTacToe"

    var body: some View {
        TwoPlayerGameView(
            title: "Tic Tac Toe",
            rules: "Take turns marking a square. X goes first. Three in a row — across, down, or diagonal — wins.",
            session: TwoPlayerSession<TicTacToeEngine>(gameID: Self.gameID) { engine, level, seed in
                TicTacToeAI.move(in: engine, level: level, seed: seed)
            },
            makeEngine: { TicTacToeEngine() },
            progress: { "Move \($0.cells.count { $0 != nil } + 1)" },
            marker: { seat, color in TicTacToeMark(seat: seat, color: color) },
            board: { session, engine in TicTacToeBoardView(session: session, engine: engine) }
        )
    }
}

/// X for seat 0, O for seat 1.
struct TicTacToeMark: View {
    let seat: Int
    let color: Color

    var body: some View {
        Image(systemName: seat == 0 ? "xmark" : "circle")
            .resizable()
            .scaledToFit()
            .fontWeight(.heavy)
            .foregroundStyle(color)
            .accessibilityLabel(seat == 0 ? "X" : "O")
    }
}

struct TicTacToeBoardView: View {
    let session: TwoPlayerSession<TicTacToeEngine>
    let engine: TicTacToeEngine

    var body: some View {
        GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height)
            let s = side / 3
            ZStack(alignment: .topLeading) {
                ForEach(0..<9, id: \.self) { cell in
                    cellView(cell, size: s)
                        .offset(x: CGFloat(cell % 3) * s, y: CGFloat(cell / 3) * s)
                }
                gridLines(side: side, s: s)
                if let line = engine.winningLine {
                    winStrike(line, s: s)
                }
            }
            .frame(width: side, height: side)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .aspectRatio(1, contentMode: .fit)
        .sensoryFeedback(.selection, trigger: engine.lastMove)
    }

    private func cellView(_ cell: Int, size s: CGFloat) -> some View {
        let seat = engine.cells[cell]
        return ZStack {
            Color.clear
            if let seat {
                TicTacToeMark(seat: seat, color: PlayerColors.of(player: session.player(ofSeat: seat)))
                    .padding(s * 0.22)
                    .transition(.scale(scale: 0.3).combined(with: .opacity))
            }
        }
        .frame(width: s, height: s)
        .contentShape(Rectangle())
        .onTapGesture { withAnimation(.spring(duration: 0.25, bounce: 0.4)) { _ = session.play(cell) } }
        .allowsHitTesting(seat == nil && session.canHumanMove)
        .animation(.spring(duration: 0.25, bounce: 0.4), value: seat)
        .accessibilityElement()
        .accessibilityLabel("Row \(cell / 3 + 1), column \(cell % 3 + 1), \(seat.map { $0 == 0 ? "X" : "O" } ?? "empty")")
        .accessibilityAddTraits(seat == nil ? .isButton : [])
    }

    private func gridLines(side: CGFloat, s: CGFloat) -> some View {
        Path { p in
            for i in 1...2 {
                p.move(to: CGPoint(x: CGFloat(i) * s, y: s * 0.08))
                p.addLine(to: CGPoint(x: CGFloat(i) * s, y: side - s * 0.08))
                p.move(to: CGPoint(x: s * 0.08, y: CGFloat(i) * s))
                p.addLine(to: CGPoint(x: side - s * 0.08, y: CGFloat(i) * s))
            }
        }
        .stroke(.secondary.opacity(0.5), style: StrokeStyle(lineWidth: 5, lineCap: .round))
        .allowsHitTesting(false)
    }

    private func winStrike(_ line: [Int], s: CGFloat) -> some View {
        let center = { (c: Int) in CGPoint(x: (CGFloat(c % 3) + 0.5) * s, y: (CGFloat(c / 3) + 0.5) * s) }
        let color = engine.winner.map { PlayerColors.of(player: session.player(ofSeat: $0)) } ?? .primary
        return Path { p in
            p.move(to: center(line[0]))
            p.addLine(to: center(line[2]))
        }
        .stroke(color, style: StrokeStyle(lineWidth: 8, lineCap: .round))
        .shadow(color: color, radius: 6)
        .transition(.opacity)
        .allowsHitTesting(false)
    }
}

#Preview {
    NavigationStack { TicTacToeView() }
}

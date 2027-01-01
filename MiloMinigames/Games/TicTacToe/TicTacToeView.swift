import SwiftUI

struct TicTacToeView: View {
    static let gameID = "ticTacToe"

    var body: some View {
        TwoPlayerGameView(
            title: "Tic Tac Toe",
            rules: "Take turns marking a square. X goes first. Three in a row wins: across, down or diagonal.",
            look: .wood,
            session: TwoPlayerSession<TicTacToeEngine>(gameID: Self.gameID) { engine, level, seed in
                TicTacToeAI.move(in: engine, level: level, seed: seed)
            },
            makeEngine: { TicTacToeEngine() },
            progress: { "Move \($0.cells.count { $0 != nil } + 1)" },
            marker: { seat, player in TicTacToeMark(seat: seat, color: PlayerColors.of(player: player)) },
            board: { session, engine in TicTacToeBoardView(session: session, engine: engine) }
        )
    }
}

/// X for seat 0, O for seat 1, painted thick like a wooden toy.
struct TicTacToeMark: View {
    let seat: Int
    let color: Color

    var body: some View {
        Canvas { ctx, size in
            let s = min(size.width, size.height), r = CGRect(x: (size.width - s) / 2, y: (size.height - s) / 2, width: s, height: s).insetBy(dx: s * 0.14, dy: s * 0.14)
            var p = Path()
            if seat == 0 {
                p.move(to: r.origin); p.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
                p.move(to: CGPoint(x: r.maxX, y: r.minY)); p.addLine(to: CGPoint(x: r.minX, y: r.maxY))
            } else {
                p.addEllipse(in: r)
            }
            let style = StrokeStyle(lineWidth: s * 0.24, lineCap: .round)
            ctx.stroke(p.offsetBy(dx: 0, dy: s * 0.06), with: .color(color.darker(0.55)), style: style)
            ctx.stroke(p, with: .linearGradient(Gradient(colors: [color.lighter(0.25), color.darker(0.08)]), startPoint: r.origin, endPoint: CGPoint(x: r.minX, y: r.maxY)), style: style)
            ctx.stroke(p.offsetBy(dx: -s * 0.02, dy: -s * 0.06), with: .color(.white.opacity(0.3)), style: StrokeStyle(lineWidth: s * 0.05, lineCap: .round))
        }
        .accessibilityElement()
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
                WoodSlab()
                gridLines(side: side, s: s)
                ForEach(0..<9, id: \.self) { cell in
                    cellView(cell, size: s)
                        .offset(x: CGFloat(cell % 3) * s, y: CGFloat(cell / 3) * s)
                }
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
                    .padding(s * 0.18)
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
        Canvas { ctx, _ in
            var p = Path()
            for i in 1...2 {
                p.move(to: CGPoint(x: CGFloat(i) * s, y: s * 0.14)); p.addLine(to: CGPoint(x: CGFloat(i) * s, y: side - s * 0.14))
                p.move(to: CGPoint(x: s * 0.14, y: CGFloat(i) * s)); p.addLine(to: CGPoint(x: side - s * 0.14, y: CGFloat(i) * s))
            }
            ctx.groove(p, width: 9)
        }
        .allowsHitTesting(false)
    }

    private func winStrike(_ line: [Int], s: CGFloat) -> some View {
        let center = { (c: Int) in CGPoint(x: (CGFloat(c % 3) + 0.5) * s, y: (CGFloat(c / 3) + 0.5) * s) }
        return StrikeView(from: center(line[0]), to: center(line[2]))
    }
}

/// The winning line, drawn from end to end.
struct StrikeView: View {
    let from: CGPoint
    let to: CGPoint
    @State private var drawn = 0.0

    var body: some View {
        let path = Path { $0.move(to: from); $0.addLine(to: to) }.trimmedPath(from: 0, to: drawn)
        ZStack {
            path.stroke(.black.opacity(0.35), style: StrokeStyle(lineWidth: 14, lineCap: .round))
            path.stroke(.white, style: StrokeStyle(lineWidth: 9, lineCap: .round))
        }
        .onAppear { withAnimation(.easeOut(duration: 0.4).delay(0.25)) { drawn = 1 } }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

#Preview {
    NavigationStack { TicTacToeView() }
}

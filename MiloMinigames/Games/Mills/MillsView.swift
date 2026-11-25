import SwiftUI

struct MillsView: View {
    static let gameID = "mills"

    var body: some View {
        TwoPlayerGameView(
            title: "Mills",
            rules: "Place your 9 pieces, then move them along the lines. Three in a line is a mill: remove one of the other side's pieces (pieces in a mill are safe while others aren't). Down to 3 pieces, you can fly anywhere. A side left with 2 pieces, or with no move, loses. When both sides are down to 3, you're offered a draw; turn it down and it's a fight to the finish. 50 moves each without a removal is also a draw.",
            session: TwoPlayerSession<MillsEngine>(gameID: Self.gameID) { engine, level, seed in
                MillsAI.move(in: engine, level: level, seed: seed)
            },
            makeEngine: { MillsEngine() },
            progress: { e in "\(e.onBoard(0) + e.inHand[0])–\(e.onBoard(1) + e.inHand[1]) pieces" },
            marker: { _, color in MillsPiece(color: color) },
            board: { session, engine in MillsBoardView(session: session, engine: engine) }
        )
    }
}

struct MillsPiece: View {
    let color: Color

    var body: some View {
        Circle()
            .fill(color.gradient)
            .overlay(Circle().strokeBorder(.white.opacity(0.7), lineWidth: 2).padding(3))
            .shadow(color: .black.opacity(0.25), radius: 2, y: 1)
    }
}

/// The board, plus the turn's in-progress choices: which piece to move, and
/// (after forming a Mill) which enemy piece to remove.
struct MillsBoardView: View {
    let session: TwoPlayerSession<MillsEngine>
    let engine: MillsEngine

    private typealias E = MillsEngine

    /// The piece picked up to move.
    @State private var selected: Int?
    /// The placement or step waiting on a removal choice.
    @State private var pending: (from: Int?, to: Int)?

    private var seat: Int { engine.currentPlayer }

    var body: some View {
        VStack(spacing: 14) {
            Text(hint)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(pending != nil ? .red : .secondary)
                .animation(.default, value: hint)
            GeometryReader { geo in
                let side = min(geo.size.width, geo.size.height)
                let step = side / 7
                ZStack(alignment: .topLeading) {
                    lines(step: step)
                    ForEach(0..<24, id: \.self) { p in
                        point(p, step: step)
                            .frame(width: step, height: step)
                            .offset(x: CGFloat(E.coordinates[p].x) * step, y: CGFloat(E.coordinates[p].y) * step)
                    }
                }
                .frame(width: side, height: side)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .aspectRatio(1, contentMode: .fit)
            HStack {
                hand(seat: session.player1Seat)
                Spacer()
                hand(seat: 1 - session.player1Seat)
            }
        }
        .sensoryFeedback(.selection, trigger: engine.moveCount)
        .sensoryFeedback(.warning, trigger: pending != nil) { _, new in new }
        .onChange(of: engine.moveCount) { selected = nil; pending = nil }
        .alert("Both sides are down to 3", isPresented: .constant(engine.isDrawOffered)) {
            Button("Draw") { withAnimation { session.update { $0.answerDrawOffer(accept: true) } } }
            Button("Keep Playing", role: .cancel) { session.update { $0.answerDrawOffer(accept: false) } }
        } message: {
            Text(session.vsComputer ? "The computer will take a draw. Call it one?" : "Call it a draw?")
        }
    }

    private var hint: String {
        guard session.canHumanMove else { return " " }
        if pending != nil { return "Mill! Tap a piece to remove" }
        if engine.isPlacing(seat) { return "Place a piece (\(engine.inHand[seat]) left)" }
        if selected != nil { return engine.canFly(seat) ? "Fly to any empty point" : "Move to a highlighted point" }
        return engine.canFly(seat) ? "Pick a piece to fly" : "Pick a piece to move"
    }

    /// Points the current tap would act on.
    private var targets: Set<Int> {
        guard session.canHumanMove else { return [] }
        if let p = pending { return Set(removableAfter(p)) }
        if engine.isPlacing(seat) { return Set(engine.destinations(from: nil, seat: seat)) }
        if let s = selected { return Set(engine.destinations(from: s, seat: seat)) }
        return []
    }

    private func removableAfter(_ p: (from: Int?, to: Int)) -> [Int] {
        engine.legalMoves().filter { $0.from == p.from && $0.to == p.to }.compactMap(\.remove)
    }

    private func tap(_ p: Int) {
        guard session.canHumanMove else { return }
        if let pend = pending {
            guard removableAfter(pend).contains(p) else { return }
            session.play(.init(from: pend.from, to: pend.to, remove: p))
            return
        }
        if engine.points[p] == seat, !engine.isPlacing(seat) {
            selected = selected == p ? nil : p
            return
        }
        guard engine.points[p] == nil else { return }
        let from: Int? = engine.isPlacing(seat) ? nil : selected
        guard engine.isPlacing(seat) || from != nil, engine.destinations(from: from, seat: seat).contains(p) else { return }
        if engine.formsMill(from: from, to: p, seat: seat), !removableAfter((from, p)).isEmpty {
            withAnimation(.spring(duration: 0.25)) { pending = (from, p) }
        } else {
            withAnimation(.spring(duration: 0.3)) { _ = session.play(.init(from: from, to: p)) }
        }
    }

    /// What's drawn on a point, showing the pending step before it's played.
    private func occupant(_ p: Int) -> Int? {
        if let pend = pending {
            if p == pend.to { return seat }
            if p == pend.from { return nil }
        }
        return engine.points[p]
    }

    private func point(_ p: Int, step: CGFloat) -> some View {
        let owner = occupant(p)
        let isTarget = targets.contains(p)
        let isLast = engine.lastMove?.to == p
        return ZStack {
            Circle().fill(.primary).frame(width: step * 0.18)
            if let owner {
                MillsPiece(color: PlayerColors.of(player: session.player(ofSeat: owner)))
                    .frame(width: step * 0.72)
                    .scaleEffect(selected == p ? 1.15 : 1)
                    .overlay {
                        if isTarget { Circle().strokeBorder(.red, lineWidth: 3).frame(width: step * 0.86) }
                        else if isLast { Circle().strokeBorder(.primary.opacity(0.35), lineWidth: 2).frame(width: step * 0.86) }
                    }
                    .transition(.scale.combined(with: .opacity))
            } else if isTarget {
                Circle().fill(PlayerColors.of(player: session.player(ofSeat: seat)).opacity(0.3)).frame(width: step * 0.42)
            }
        }
        .frame(width: step, height: step)
        .contentShape(Rectangle())
        .onTapGesture { withAnimation(.spring(duration: 0.25)) { tap(p) } }
        .animation(.spring(duration: 0.3), value: owner)
        .accessibilityElement()
        .accessibilityLabel(label(p, owner: owner))
        .accessibilityAddTraits(isTarget || (owner == seat && !engine.isPlacing(seat)) ? .isButton : [])
    }

    private func label(_ p: Int, owner: Int?) -> String {
        let c = E.coordinates[p]
        let what = owner.map { session.name(ofSeat: $0) + "'s piece" } ?? "empty"
        return "Point \(p + 1), column \(c.x + 1), row \(c.y + 1), \(what)"
    }

    private func lines(step: CGFloat) -> some View {
        Path { path in
            for line in E.mills {
                let a = E.coordinates[line[0]], b = E.coordinates[line[2]]
                path.move(to: CGPoint(x: (CGFloat(a.x) + 0.5) * step, y: (CGFloat(a.y) + 0.5) * step))
                path.addLine(to: CGPoint(x: (CGFloat(b.x) + 0.5) * step, y: (CGFloat(b.y) + 0.5) * step))
            }
        }
        .stroke(.secondary.opacity(0.6), lineWidth: 3)
        .allowsHitTesting(false)
    }

    /// Pieces still to place, and pieces on the board, for one seat.
    private func hand(seat s: Int) -> some View {
        let color = PlayerColors.of(player: session.player(ofSeat: s))
        return VStack(alignment: s == session.player1Seat ? .leading : .trailing, spacing: 4) {
            HStack(spacing: 3) {
                ForEach(0..<engine.inHand[s], id: \.self) { _ in MillsPiece(color: color).frame(width: 14, height: 14) }
            }
            .frame(height: 14)
            Text("\(engine.inHand[s]) to place · \(engine.onBoard(s)) on board")
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}

#Preview {
    NavigationStack { MillsView() }
}

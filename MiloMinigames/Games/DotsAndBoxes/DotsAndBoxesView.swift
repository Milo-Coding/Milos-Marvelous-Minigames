import SwiftUI

struct DotsAndBoxesView: View {
    static let gameID = "dotsAndBoxes"
    private typealias Engine = DotsAndBoxesEngine

    @AppStorage("dotsAndBoxes.useCustomSize") private var useCustomSize = false
    @AppStorage("dotsAndBoxes.customRows") private var customRows = 6
    @AppStorage("dotsAndBoxes.customCols") private var customCols = 5

    var body: some View {
        TwoPlayerGameView(
            title: "Dots and Boxes",
            rules: "Take turns drawing a line between two dots. Close a box to claim it and go again. Most boxes wins.",
            look: .paper,
            session: TwoPlayerSession<DotsAndBoxesEngine>(gameID: Self.gameID) { engine, level, seed in
                DotsAndBoxesAI(level: level, seed: seed).move(in: engine)
            },
            makeEngine: { useCustomSize ? Engine(rows: rows.wrappedValue, cols: cols.wrappedValue) : Engine(rows: Engine.standardSize, cols: Engine.standardSize) },
            remake: { Engine(rows: $0.rows, cols: $0.cols) },
            progress: { "\($0.rows)×\($0.cols) · \($0.owners.count { $0 != nil }) of \(plural($0.owners.count, "box", "boxes")) closed" },
            score: { $0.score(of: $1) },
            marker: { _, player in PencilMark(player: player) },
            options: { sizeCard },
            board: { session, engine in DotsAndBoxesBoardView(session: session, engine: engine) }
        )
        .sensoryFeedback(.selection, trigger: useCustomSize)
    }

    // Stored sizes are kept inside the limits, in case they predate a change.
    private var rows: Binding<Int> { clamped($customRows, Engine.minSize...Engine.maxRows) }
    private var cols: Binding<Int> { clamped($customCols, Engine.minSize...Engine.maxCols) }

    private func clamped(_ value: Binding<Int>, _ range: ClosedRange<Int>) -> Binding<Int> {
        Binding(get: { min(max(value.wrappedValue, range.lowerBound), range.upperBound) },
                set: { value.wrappedValue = min(max($0, range.lowerBound), range.upperBound) })
    }

    private var sizeCard: some View {
        OptionCard(title: "Board") {
            ToyPicker(options: [(false, "\(Engine.standardSize) × \(Engine.standardSize)"), (true, "Custom")], selection: $useCustomSize, tint: TableLook.paper.tint)
            if useCustomSize {
                HStack(spacing: 16) {
                    VStack {
                        Stepper("Rows: \(rows.wrappedValue)", value: rows, in: Engine.minSize...Engine.maxRows)
                        Stepper("Columns: \(cols.wrappedValue)", value: cols, in: Engine.minSize...Engine.maxCols)
                    }
                    BoardSizePreview(rows: rows.wrappedValue, cols: cols.wrappedValue).accessibilityHidden(true)
                }
            }
        }
    }
}

/// How a player fills a box: Player 1 hatches one way, Player 2 crosses.
struct PencilMark: View {
    let player: Int

    var body: some View {
        Canvas { ctx, size in
            let c = PlayerColors.of(player: player), r = CGRect(origin: .zero, size: size).insetBy(dx: size.width * 0.1, dy: size.height * 0.1)
            ctx.fill(Path(r), with: .color(c.opacity(0.22)))
            ctx.clip(to: Path(r))
            var p = Path()
            let step = max(5, size.width / 6)
            for (i, x) in stride(from: -r.height, to: r.width, by: step).enumerated() {
                p.addInk(from: CGPoint(x: r.minX + x, y: r.maxY), to: CGPoint(x: r.minX + x + r.height, y: r.minY), seed: i, wobble: 1)
                if player == 1 { p.addInk(from: CGPoint(x: r.minX + x, y: r.minY), to: CGPoint(x: r.minX + x + r.height, y: r.maxY), seed: i + 50, wobble: 1) }
            }
            ctx.stroke(p, with: .color(c.opacity(0.75)), style: StrokeStyle(lineWidth: max(1.5, size.width * 0.035), lineCap: .round))
        }
    }
}

struct DotsAndBoxesBoardView: View {
    let session: TwoPlayerSession<DotsAndBoxesEngine>
    let engine: DotsAndBoxesEngine

    static let marginRatio: CGFloat = 0.3

    var body: some View {
        GeometryReader { geo in
            // Margin is a fraction of a box so dots on the edge stay tappable.
            let s = min(geo.size.width / (CGFloat(engine.cols) + 2 * Self.marginRatio),
                        geo.size.height / (CGFloat(engine.rows) + 2 * Self.marginRatio))
            let margin = s * Self.marginRatio
            let point = { (r: Int, c: Int) in CGPoint(x: margin + CGFloat(c) * s, y: margin + CGFloat(r) * s) }

            ZStack(alignment: .topLeading) {
                ForEach(0..<(engine.rows * engine.cols), id: \.self) { box in
                    if let owner = engine.owners[box] {
                        let r = box / engine.cols, c = box % engine.cols
                        PencilMark(player: session.player(ofSeat: owner))
                            .frame(width: s, height: s)
                            .position(x: point(r, c).x + s / 2, y: point(r, c).y + s / 2)
                            .transition(.scale.combined(with: .opacity))
                            .accessibilityLabel("Box row \(r + 1), column \(c + 1), \(session.name(ofSeat: owner))")
                    }
                }

                ForEach(0..<engine.lineCount, id: \.self) { line in
                    lineView(line, s: s, point: point)
                }

                ForEach(0...engine.rows, id: \.self) { r in
                    ForEach(0...engine.cols, id: \.self) { c in
                        Circle()
                            .fill(Color.print)
                            .frame(width: s * 0.16, height: s * 0.16)
                            .position(point(r, c))
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }
                }
            }
            .frame(width: CGFloat(engine.cols) * s + 2 * margin, height: CGFloat(engine.rows) * s + 2 * margin)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .animation(.easeOut(duration: 0.2), value: engine)
        }
        .sensoryFeedback(.selection, trigger: engine.lastMove)
        .aspectRatio((CGFloat(engine.cols) + 2 * Self.marginRatio) / (CGFloat(engine.rows) + 2 * Self.marginRatio), contentMode: .fit)
    }

    @ViewBuilder
    private func lineView(_ line: Int, s: CGFloat, point: (Int, Int) -> CGPoint) -> some View {
        let p = engine.position(of: line)
        let start = point(p.row, p.col)
        let mid = p.horizontal ? CGPoint(x: start.x + s / 2, y: start.y) : CGPoint(x: start.x, y: start.y + s / 2)
        let owner = engine.drawnBy[line]
        let isLast = engine.lastMove == line
        let end = p.horizontal ? CGPoint(x: start.x + s, y: start.y) : CGPoint(x: start.x, y: start.y + s)
        let color = owner.map { PlayerColors.of(player: session.player(ofSeat: $0)) }

        ZStack {
            if let color {
                PencilLine(from: start, to: end, origin: CGPoint(x: mid.x - s * (p.horizontal ? 0.3 : 0.2), y: mid.y - s * (p.horizontal ? 0.2 : 0.3)),
                           seed: line, color: isLast ? color : color.darker(0.1), width: s * (isLast ? 0.13 : 0.09))
            } else {
                Capsule().fill(Color.print.opacity(0.1)).frame(width: p.horizontal ? s * 0.5 : 3, height: p.horizontal ? 3 : s * 0.5)
            }
        }
        .frame(width: p.horizontal ? s * 0.6 : s * 0.4, height: p.horizontal ? s * 0.4 : s * 0.6)
        .contentShape(Rectangle())
        .position(mid)
        .onTapGesture { _ = session.play(line) }
        .allowsHitTesting(owner == nil && session.canHumanMove)
        .accessibilityElement()
        .accessibilityLabel(lineLabel(p, owner: owner))
        .accessibilityAddTraits(owner == nil ? .isButton : [])
    }

    private func lineLabel(_ p: (horizontal: Bool, row: Int, col: Int), owner: Int?) -> String {
        let where_ = p.horizontal
            ? "Horizontal line, row \(p.row + 1), columns \(p.col + 1) to \(p.col + 2)"
            : "Vertical line, column \(p.col + 1), rows \(p.row + 1) to \(p.row + 2)"
        return owner.map { "\(where_), drawn by \(session.name(ofSeat: $0))" } ?? where_
    }
}

/// A line drawn from dot to dot, as if by a pencil.
private struct PencilLine: View {
    let from: CGPoint
    let to: CGPoint
    /// Where this view's corner sits on the board.
    let origin: CGPoint
    let seed: Int
    let color: Color
    let width: CGFloat
    @State private var drawn = 0.0

    var body: some View {
        Path.ink(from: CGPoint(x: from.x - origin.x, y: from.y - origin.y), to: CGPoint(x: to.x - origin.x, y: to.y - origin.y), seed: seed, wobble: width * 0.3)
            .trimmedPath(from: 0, to: drawn)
            .stroke(color, style: StrokeStyle(lineWidth: width, lineCap: .round))
            .onAppear { withAnimation(.easeOut(duration: 0.18)) { drawn = 1 } }
    }
}

/// Small dot grid showing the chosen custom size on the setup screen.
struct BoardSizePreview: View {
    let rows: Int
    let cols: Int

    var body: some View {
        Canvas { ctx, size in
            let d: CGFloat = 5
            // Inset by the dot size so edge dots aren't clipped.
            let step = min((size.width - d) / CGFloat(cols), (size.height - d) / CGFloat(rows))
            let origin = CGPoint(x: (size.width - step * CGFloat(cols)) / 2, y: (size.height - step * CGFloat(rows)) / 2)
            var grid = Path()
            for r in 0...rows {
                grid.move(to: CGPoint(x: origin.x, y: origin.y + CGFloat(r) * step))
                grid.addLine(to: CGPoint(x: origin.x + CGFloat(cols) * step, y: origin.y + CGFloat(r) * step))
            }
            for c in 0...cols {
                grid.move(to: CGPoint(x: origin.x + CGFloat(c) * step, y: origin.y))
                grid.addLine(to: CGPoint(x: origin.x + CGFloat(c) * step, y: origin.y + CGFloat(rows) * step))
            }
            ctx.stroke(grid, with: .color(.secondary.opacity(0.25)), lineWidth: 1)
            for r in 0...rows {
                for c in 0...cols {
                    let p = CGPoint(x: origin.x + CGFloat(c) * step, y: origin.y + CGFloat(r) * step)
                    ctx.fill(Path(ellipseIn: CGRect(x: p.x - d / 2, y: p.y - d / 2, width: d, height: d)), with: .color(.primary))
                }
            }
        }
        .frame(width: 90, height: 110)
        .animation(.default, value: rows * 100 + cols)
    }
}

#Preview {
    NavigationStack { DotsAndBoxesView() }
}

import SwiftUI

struct CatHatchView: View {
    @State private var game = CatHatchGame()

    static let paints: [Color] = [
        Color(red: 0.93, green: 0.33, blue: 0.36),
        Color(red: 0.25, green: 0.50, blue: 0.93),
        Color(red: 0.32, green: 0.74, blue: 0.36),
        Color(red: 0.98, green: 0.74, blue: 0.16),
        Color(red: 0.63, green: 0.38, blue: 0.88),
        Color(red: 0.10, green: 0.68, blue: 0.68),
    ]
    static let tint = Color(red: 0.88, green: 0.52, blue: 0.26)

    static func paint(_ color: Int) -> Color { paints[color % paints.count] }
    static func mark(_ color: Int) -> String { ColorMark.symbol(color) }

    static let rules = """
        Drag a block to slide it around the room, one cell at a time. Each block is a hatch for cats of its color: slide it onto one and the cat drops in. A cat of any other color is in the way, and so is the furniture.

        The number on a block is how many more cats it takes. Once it's full, it's gone. Sometimes you have to move a block out of the way first.

        Send every cat home in few moves to earn more stars. Dragging one block counts as a single move, however far it goes and even if you let go on the way, until you move another. Undo takes back a whole drag, but the move still counts.

        Every fifth level is a Challenge with more blocks shut in.
        """

    var body: some View {
        LevelScreen(session: game.session, title: "Cat Hatch", tint: Self.tint, rules: Self.rules,
                    summary: { "\($0.dropped)/\($0.totalCats) cats · \($0.moves) move\($0.moves == 1 ? "" : "s")" },
                    result: { ("All Cats Home!", "\($0.moves) moves\($0.stars == 3 ? "" : " · 3 stars takes \($0.starLimits.three)")") }, hasColorMarks: true) { playing($0) }
    }

    private func playing(_ engine: CatHatchEngine) -> some View {
        VStack(spacing: 16) {
            HStack {
                HStack(spacing: 8) {
                    CatFigure(color: 3).frame(width: 38, height: 38)
                    Text("\(engine.dropped)/\(engine.totalCats)")
                        .font(.system(.title, design: .rounded, weight: .bold).monospacedDigit())
                        .contentTransition(.numericText())
                }
                .accessibilityElement()
                .accessibilityLabel("\(engine.dropped) of \(engine.totalCats) cats home")
                Spacer()
                MoveStars(label: "Moves", count: engine.moves, stars: engine.stars, limits: engine.starLimits)
            }
            Spacer(minLength: 0)
            CatHatchBoard(game: game, engine: engine)
            Spacer(minLength: 0)
            HStack(spacing: 12) {
                Button { withAnimation(.spring(duration: 0.3)) { game.undo() } } label: { Label("Undo", systemImage: "arrow.uturn.backward") }
                    .disabled(!engine.canUndo)
                Button { withAnimation(.spring(duration: 0.3)) { game.session.restart() } } label: { Label("Restart", systemImage: "arrow.counterclockwise") }
                    .disabled(!engine.hasStarted)
            }
            .buttonStyle(ToyButtonStyle(kind: .plain))
        }
        .padding()
        .sensoryFeedback(.selection, trigger: game.drops)
        .sensoryFeedback(.success, trigger: game.emptied)
    }
}

/// The square board: Walls, Cats, and the Blocks that slide over them.
struct CatHatchBoard: View {
    let game: CatHatchGame
    let engine: CatHatchEngine

    private static let space = "catHatchBoard"

    var body: some View {
        GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height)
            let s = side / CGFloat(engine.size)
            ZStack(alignment: .topLeading) {
                RoomArt(size: engine.size, furniture: engine.walls)
                .accessibilityHidden(true)
                ForEach(engine.cats) { cat in
                    CatFigure(color: cat.color)
                        .padding(s * 0.08)
                        .frame(width: s, height: s)
                        .offset(x: CGFloat(cat.cell.col) * s, y: CGFloat(cat.cell.row) * s)
                        // Shrinks about its own cell; the offset doesn't move the default anchor.
                        .transition(.scale(scale: 0.2, anchor: UnitPoint(x: CGFloat(cat.cell.col) + 0.5, y: CGFloat(cat.cell.row) + 0.5))
                            .combined(with: .opacity))
                        // Above the Blocks, so a Cat is seen dropping into its hatch.
                        .zIndex(3)
                        .accessibilityElement()
                        .accessibilityLabel("\(CatHatchEngine.colorNames[cat.color]) cat, row \(cat.cell.row + 1), column \(cat.cell.col + 1)")
                }
                ForEach(engine.blocks) { b in
                    BlockArt(block: b, unit: s, lifted: game.dragging == b.id)
                        .frame(width: CGFloat(b.width) * s, height: CGFloat(b.height) * s)
                        .contentShape(CellsShape(cells: b.shape))
                        .offset(x: CGFloat(b.col) * s, y: CGFloat(b.row) * s)
                        .zIndex(game.dragging == b.id ? 2 : 1)
                        .gesture(
                            DragGesture(minimumDistance: 4, coordinateSpace: .named(Self.space))
                                .onChanged { v in
                                    withAnimation(.spring(duration: 0.18)) {
                                        game.drag(b.id, toRows: Int((v.translation.height / s).rounded()),
                                                  cols: Int((v.translation.width / s).rounded()))
                                    }
                                }
                                .onEnded { _ in game.endDrag() }
                        )
                        .transition(.scale(scale: 0.5, anchor: UnitPoint(x: CGFloat(b.col) / CGFloat(b.width) + 0.5, y: CGFloat(b.row) / CGFloat(b.height) + 0.5))
                            .combined(with: .opacity))
                        .accessibilityElement()
                        .accessibilityLabel("\(CatHatchEngine.colorNames[b.color]) block, room for \(b.room) more")
                }
            }
            .frame(width: side, height: side)
            .coordinateSpace(.named(Self.space))
            .clipShape(RoundedRectangle(cornerRadius: 14))
            .animation(.spring(duration: 0.35), value: engine.cats.map(\.id))
            .animation(.spring(duration: 0.35), value: engine.blocks.map(\.id))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .aspectRatio(1, contentMode: .fit)
    }
}

/// A wooden floor with sunlight falling across it, and furniture on the Walls.
struct RoomArt: View {
    let size: Int
    let furniture: Set<CatHatchEngine.Cell>

    var body: some View {
        Canvas { ctx, canvas in
            let s = canvas.width / CGFloat(size)
            let wood = Color(red: 0.90, green: 0.74, blue: 0.55)
            ctx.fill(Path(CGRect(origin: .zero, size: canvas)), with: .color(wood))
            // Planks, each a cell high, with staggered joints.
            for r in 0..<size {
                let y = CGFloat(r) * s
                if r % 2 == 1 { ctx.fill(Path(CGRect(x: 0, y: y, width: canvas.width, height: s)), with: .color(wood.darker(0.05))) }
                ctx.fill(Path(CGRect(x: 0, y: y, width: canvas.width, height: 1)), with: .color(wood.darker(0.22)))
                for c in stride(from: r * 2 % 3, to: size, by: 3) {
                    ctx.fill(Path(CGRect(x: CGFloat(c) * s, y: y, width: 1, height: s)), with: .color(wood.darker(0.22)))
                }
            }
            // Faint cell lines, so distances can be counted.
            for c in 1..<size {
                ctx.fill(Path(CGRect(x: CGFloat(c) * s - 0.5, y: 0, width: 1, height: canvas.height)), with: .color(.white.opacity(0.18)))
            }
            // Two panes of sunlight.
            for x in [0.08, 0.42] {
                var pane = Path()
                pane.move(to: CGPoint(x: canvas.width * (x + 0.22), y: 0)); pane.addLine(to: CGPoint(x: canvas.width * (x + 0.5), y: 0))
                pane.addLine(to: CGPoint(x: canvas.width * (x + 0.28), y: canvas.height)); pane.addLine(to: CGPoint(x: canvas.width * x, y: canvas.height))
                pane.closeSubpath()
                ctx.fill(pane, with: .color(Color(red: 1, green: 0.95, blue: 0.7).opacity(0.28)))
            }
            for w in furniture {
                let rect = CGRect(x: CGFloat(w.col) * s, y: CGFloat(w.row) * s, width: s, height: s)
                switch (w.row * 7 + w.col * 5) % 3 {
                case 0: plant(ctx, rect)
                case 1: books(ctx, rect)
                default: stool(ctx, rect)
                }
            }
        }
    }

    /// The dark mat under each piece, so it reads as a cell nothing can enter.
    private func base(_ ctx: GraphicsContext, _ r: CGRect) {
        let p = Path(roundedRect: r.insetBy(dx: r.width * 0.04, dy: r.width * 0.04), cornerRadius: r.width * 0.16)
        ctx.fill(p, with: .color(Color(red: 0.36, green: 0.25, blue: 0.20)))
        ctx.stroke(p, with: .color(.black.opacity(0.35)), lineWidth: 1.5)
    }

    private func plant(_ ctx: GraphicsContext, _ r: CGRect) {
        base(ctx, r)
        let s = r.width, c = CGPoint(x: r.midX, y: r.midY)
        ctx.fill(Path(ellipseIn: CGRect(x: c.x - s * 0.3, y: c.y - s * 0.3, width: s * 0.6, height: s * 0.6)), with: .color(Color(red: 0.80, green: 0.45, blue: 0.32)))
        for i in 0..<7 {
            var leaf = ctx
            leaf.translateBy(x: c.x, y: c.y)
            leaf.rotate(by: .degrees(Double(i) * 360 / 7))
            leaf.fill(Path(ellipseIn: CGRect(x: s * 0.02, y: -s * 0.09, width: s * 0.38, height: s * 0.18)),
                      with: .color(Color(red: 0.25, green: i % 2 == 0 ? 0.56 : 0.66, blue: 0.32)))
        }
    }

    private func books(_ ctx: GraphicsContext, _ r: CGRect) {
        base(ctx, r)
        let s = r.width
        for (i, color) in [Color(red: 0.72, green: 0.26, blue: 0.25), Color(red: 0.93, green: 0.86, blue: 0.72), Color(red: 0.24, green: 0.40, blue: 0.55)].enumerated() {
            let w = s * (0.7 - CGFloat(i) * 0.08)
            let book = CGRect(x: r.midX - w / 2 + s * 0.03 * CGFloat(i % 2), y: r.minY + s * (0.66 - CGFloat(i) * 0.2), width: w, height: s * 0.18)
            ctx.fill(Path(roundedRect: book, cornerRadius: s * 0.03), with: .color(color))
            ctx.fill(Path(CGRect(x: book.minX + w * 0.12, y: book.minY, width: w * 0.06, height: book.height)), with: .color(.white.opacity(0.5)))
        }
    }

    private func stool(_ ctx: GraphicsContext, _ r: CGRect) {
        base(ctx, r)
        let s = r.width
        let seat = r.insetBy(dx: s * 0.15, dy: s * 0.15)
        ctx.fill(Path(roundedRect: seat, cornerRadius: s * 0.2), with: .linearGradient(Gradient(colors: [Color(red: 0.56, green: 0.58, blue: 0.68), Color(red: 0.40, green: 0.42, blue: 0.54)]),
                                                                                    startPoint: seat.origin, endPoint: CGPoint(x: seat.minX, y: seat.maxY)))
        ctx.fill(Path(ellipseIn: CGRect(x: r.midX - s * 0.05, y: r.midY - s * 0.05, width: s * 0.1, height: s * 0.1)), with: .color(.black.opacity(0.35)))
    }
}

/// The union of a Block's cells, in a frame of the Block's width × height cells.
struct CellsShape: Shape {
    let cells: [CatHatchEngine.Cell]

    func path(in rect: CGRect) -> Path {
        let w = CGFloat((cells.map(\.col).max() ?? 0) + 1), h = CGFloat((cells.map(\.row).max() ?? 0) + 1)
        let cw = rect.width / w, ch = rect.height / h
        var p = Path()
        for c in cells {
            p.addRect(CGRect(x: rect.minX + CGFloat(c.col) * cw, y: rect.minY + CGFloat(c.row) * ch, width: cw, height: ch))
        }
        return p
    }
}

/// One smooth outline around a Block's cells, so its sides run straight past
/// every join and its inside corners are as round as its outside ones.
enum CellsOutline {
    /// `inset` pulls the outline in from the cells' edges, `corner` rounds the
    /// corners that stick out and `notch` those that turn in, all in cells.
    static func path(_ shape: [CatHatchEngine.Cell], unit: CGFloat, inset: CGFloat, corner: CGFloat, notch: CGFloat) -> Path {
        struct Edge { let x, y, dx, dy: Int }
        let cells = Set(shape)
        func has(_ r: Int, _ c: Int) -> Bool { cells.contains(.init(r, c)) }
        // The sides with no neighbor, each running clockwise around its cell.
        var edges: [Edge] = []
        for c in shape {
            if !has(c.row - 1, c.col) { edges.append(Edge(x: c.col, y: c.row, dx: 1, dy: 0)) }
            if !has(c.row, c.col + 1) { edges.append(Edge(x: c.col + 1, y: c.row, dx: 0, dy: 1)) }
            if !has(c.row + 1, c.col) { edges.append(Edge(x: c.col + 1, y: c.row + 1, dx: -1, dy: 0)) }
            if !has(c.row, c.col - 1) { edges.append(Edge(x: c.col, y: c.row + 1, dx: 0, dy: -1)) }
        }
        var path = Path()
        while let first = edges.popLast() {
            // Follow the sides around, keeping only the corners. Where two
            // cells touch at a corner, turn right to stay on the same cell.
            var corners: [(point: CGPoint, turn: Int)] = []
            var edge = first
            while true {
                let x = edge.x + edge.dx, y = edge.y + edge.dy
                func turn(_ e: Edge) -> Int { edge.dx * e.dy - edge.dy * e.dx }
                let i = edges.indices.filter { edges[$0].x == x && edges[$0].y == y }.max { turn(edges[$0]) < turn(edges[$1]) }
                let isBack = first.x == x && first.y == y && i.map { turn(edges[$0]) < turn(first) } ?? true
                let next = isBack ? first : edges.remove(at: i!)
                if turn(next) != 0 {
                    corners.append((CGPoint(x: (CGFloat(x) - inset * CGFloat(edge.dy + next.dy)) * unit,
                                            y: (CGFloat(y) + inset * CGFloat(edge.dx + next.dx)) * unit), turn(next)))
                }
                if isBack { break }
                edge = next
            }
            let last = corners[corners.count - 1].point
            path.move(to: CGPoint(x: (last.x + corners[0].point.x) / 2, y: (last.y + corners[0].point.y) / 2))
            for (k, c) in corners.enumerated() {
                path.addArc(tangent1End: c.point, tangent2End: corners[(k + 1) % corners.count].point, radius: (c.turn > 0 ? corner : notch) * unit)
            }
            path.closeSubpath()
        }
        return path
    }
}

/// A Block: a chunky colored frame around a dark hatch, and a badge with how
/// many more Cats it takes.
struct BlockArt: View {
    @AppStorage(ColorMark.settingKey) private var showsMarks = ColorMark.isOnByDefault
    let block: CatHatchEngine.Block
    let unit: CGFloat
    let lifted: Bool

    var body: some View {
        let color = CatHatchView.paint(block.color)
        ZStack(alignment: .topLeading) {
            Canvas { ctx, _ in
                let s = unit
                let outer = CellsOutline.path(block.shape, unit: s, inset: 0.05, corner: 0.18, notch: 0.1)
                let inner = CellsOutline.path(block.shape, unit: s, inset: 0.2, corner: 0.12, notch: 0.2)
                ctx.fill(outer, with: .color(color.darker(0.25)))
                var top = ctx
                top.translateBy(x: 0, y: -s * 0.04)
                top.fill(outer, with: .color(color))
                top.fill(inner, with: .color(color.darker(0.55)))
                top.stroke(inner, with: .color(.black.opacity(0.25)), lineWidth: 1.5)
            }
            ForEach(showsMarks ? block.shape : [], id: \.self) { c in
                Image(systemName: CatHatchView.mark(block.color))
                    .font(.system(size: unit * 0.26))
                    .foregroundStyle(color.opacity(0.45))
                    .frame(width: unit, height: unit)
                    .offset(x: CGFloat(c.col) * unit, y: CGFloat(c.row) * unit - unit * 0.04)
            }
            if let first = block.shape.first {
                Text("\(block.room)")
                    .font(.system(size: unit * 0.3, weight: .black, design: .rounded))
                    .foregroundStyle(.white)
                    .frame(width: unit * 0.36, height: unit * 0.36)
                    .background(Circle().fill(color.darker(0.4)).stroke(.white.opacity(0.8), lineWidth: 1.5))
                    .contentTransition(.numericText(countsDown: true))
                    .offset(x: (CGFloat(first.col) + 0.05) * unit, y: (CGFloat(first.row) + 0.01) * unit)
            }
        }
        .scaleEffect(lifted ? 1.04 : 1)
        .shadow(color: .black.opacity(lifted ? 0.35 : 0.15), radius: lifted ? 6 : 2, y: lifted ? 4 : 1)
    }
}

/// A round, sitting cat in one of the Cat Hatch colors, with any Mark on the tummy.
struct CatFigure: View {
    @AppStorage(ColorMark.settingKey) private var showsMarks = ColorMark.isOnByDefault
    let color: Int

    var body: some View {
        let fur = CatHatchView.paint(color)
        Canvas { ctx, size in
            let w = size.width, h = size.height
            let ink = Color(red: 0.18, green: 0.13, blue: 0.16)
            // Body and head.
            let body = Path(ellipseIn: CGRect(x: w * 0.14, y: h * 0.36, width: w * 0.72, height: h * 0.6))
            let head = Path(ellipseIn: CGRect(x: w * 0.16, y: h * 0.12, width: w * 0.68, height: h * 0.52))
            var ears = Path()
            ears.move(to: CGPoint(x: w * 0.2, y: h * 0.32)); ears.addLine(to: CGPoint(x: w * 0.22, y: h * 0.02)); ears.addLine(to: CGPoint(x: w * 0.44, y: h * 0.18))
            ears.move(to: CGPoint(x: w * 0.8, y: h * 0.32)); ears.addLine(to: CGPoint(x: w * 0.78, y: h * 0.02)); ears.addLine(to: CGPoint(x: w * 0.56, y: h * 0.18))
            for p in [ears, body, head] {
                ctx.fill(p, with: .color(fur))
                ctx.stroke(p, with: .color(ink.opacity(0.6)), lineWidth: max(1, w * 0.03))
            }
            ctx.fill(Path(ellipseIn: CGRect(x: w * 0.32, y: h * 0.62, width: w * 0.36, height: h * 0.3)), with: .color(.white.opacity(0.75)))
            // Face.
            for x in [0.37, 0.63] {
                ctx.fill(Path(ellipseIn: CGRect(x: w * x - w * 0.05, y: h * 0.32, width: w * 0.1, height: h * 0.12)), with: .color(ink))
                ctx.fill(Path(ellipseIn: CGRect(x: w * x - w * 0.02, y: h * 0.335, width: w * 0.035, height: h * 0.04)), with: .color(.white))
            }
            var mouth = Path()
            mouth.move(to: CGPoint(x: w * 0.44, y: h * 0.48))
            mouth.addQuadCurve(to: CGPoint(x: w * 0.5, y: h * 0.48), control: CGPoint(x: w * 0.47, y: h * 0.53))
            mouth.addQuadCurve(to: CGPoint(x: w * 0.56, y: h * 0.48), control: CGPoint(x: w * 0.53, y: h * 0.53))
            ctx.stroke(mouth, with: .color(ink), lineWidth: max(1, w * 0.025))
            ctx.fill(Path(ellipseIn: CGRect(x: w * 0.2, y: h * 0.42, width: w * 0.1, height: h * 0.06)), with: .color(.pink.opacity(0.5)))
            ctx.fill(Path(ellipseIn: CGRect(x: w * 0.7, y: h * 0.42, width: w * 0.1, height: h * 0.06)), with: .color(.pink.opacity(0.5)))
        }
        .overlay {
            GeometryReader { g in
                if showsMarks {
                    Image(systemName: CatHatchView.mark(color))
                        .font(.system(size: g.size.width * 0.2))
                        .foregroundStyle(fur.darker(0.3))
                        .position(x: g.size.width * 0.5, y: g.size.height * 0.77)
                }
            }
        }
        .accessibilityHidden(true)
    }
}

#Preview {
    NavigationStack { CatHatchView() }
}

import SwiftUI

struct CatHatchView: View {
    @State private var game = CatHatchGame()
    @State private var confirmAbandon = false
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dismiss) private var dismiss

    static let paints: [Color] = [
        Color(red: 0.93, green: 0.33, blue: 0.36),
        Color(red: 0.25, green: 0.50, blue: 0.93),
        Color(red: 0.32, green: 0.74, blue: 0.36),
        Color(red: 0.98, green: 0.74, blue: 0.16),
        Color(red: 0.63, green: 0.38, blue: 0.88),
    ]
    /// A mark per color, so colors can be told apart without relying on hue.
    static let marks = ["heart.fill", "drop.fill", "leaf.fill", "star.fill", "moon.fill"]

    static func paint(_ color: Int) -> Color { paints[color % paints.count] }
    static func mark(_ color: Int) -> String { marks[color % marks.count] }

    static let rules = "Drag a block to slide it around the board, one cell at a time. Each block is a hatch for cats of its color: slide it onto a cat of its color and the cat drops in. A cat of any other color is in the way. The number on a block is how many more cats it takes; once it's full, it's gone. Sometimes you have to move a block out of the way first. Drop every cat before time runs out. Undo takes back a whole drag."

    var body: some View {
        Group {
            if let engine = game.engine {
                playing(engine)
            } else if game.isDealing {
                ProgressView("Rounding up the cats…")
            } else {
                PuzzleSetupView(
                    gameID: CatHatchGame.gameID,
                    rules: Self.rules,
                    savedSummary: game.pendingSave.map { summary($0) },
                    startNeedsConfirmation: game.newGameNeedsConfirmation,
                    onResume: game.resumeSave,
                    onStart: { game.abandon(); game.newGame($0) }
                )
            }
        }
        .navigationTitle("Cat Hatch")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if game.engine != nil {
                if game.canPause && !game.isPaused {
                    Button("Pause", systemImage: "pause.fill") { withAnimation { game.pause() } }
                }
                Button("New Game") {
                    if game.newGameNeedsConfirmation { confirmAbandon = true } else { game.abandon() }
                }
            }
        }
        .confirmationDialog("Abandon current game?", isPresented: $confirmAbandon, titleVisibility: .visible) {
            Button("Abandon Game", role: .destructive) { game.abandon() }
        }
        .onAppear {
            game.loadSave()
            game.isOnScreen = scenePhase == .active
        }
        .onDisappear {
            game.isOnScreen = false
            game.endDrag()
            game.persist()
        }
        .onChange(of: scenePhase) { _, phase in
            game.isOnScreen = phase == .active
            if phase != .active {
                game.pause()
                game.persist()
            }
        }
    }

    private func summary(_ e: CatHatchEngine) -> String {
        "\(e.difficulty.title) · \(e.dropped)/\(e.totalCats) cats · \(clockText(e.timeLeft)) left"
    }

    private func playing(_ engine: CatHatchEngine) -> some View {
        VStack(spacing: 16) {
            HStack {
                VStack(alignment: .leading) {
                    Text("Time").font(.caption).foregroundStyle(.secondary)
                    Text(clockText(engine.timeLeft))
                        .font(.title.bold().monospacedDigit())
                        .foregroundStyle(engine.timeLeft < 20 ? .red : .primary)
                        .contentTransition(.numericText(countsDown: true))
                }
                Spacer()
                VStack(alignment: .trailing) {
                    Text("Cats").font(.caption).foregroundStyle(.secondary)
                    Text("\(engine.dropped)/\(engine.totalCats)")
                        .font(.title.bold().monospacedDigit())
                        .contentTransition(.numericText())
                }
            }
            .accessibilityElement(children: .combine)

            CatHatchBoard(game: game, engine: engine)

            Button {
                withAnimation(.spring(duration: 0.3)) { game.undo() }
            } label: {
                Label("Undo", systemImage: "arrow.uturn.backward").font(.headline).padding(.horizontal, 6)
            }
            .buttonStyle(.bordered)
            .tint(.purple)
            .disabled(!engine.canUndo)
            Spacer(minLength: 0)
        }
        .padding()
        .opacity(game.isPaused ? 0 : 1)
        .allowsHitTesting(!game.isPaused && !engine.isFinished)
        .accessibilityHidden(game.isPaused)
        .sensoryFeedback(.selection, trigger: game.drops)
        .sensoryFeedback(.success, trigger: game.emptied)
        .overlay {
            if game.isPaused && !engine.isFinished {
                pauseCard(engine)
            } else if engine.isFinished {
                endCard(engine).transition(.scale(scale: 0.6).combined(with: .opacity))
            }
        }
        .animation(.spring(duration: 0.5, bounce: 0.4), value: engine.isFinished)
    }

    /// Covers the board so a paused game can't be studied.
    private func pauseCard(_ engine: CatHatchEngine) -> some View {
        VStack(spacing: 14) {
            Image(systemName: "pause.circle.fill").font(.system(size: 56)).foregroundStyle(.purple)
            Text("Paused").font(.largeTitle.bold())
            Text(summary(engine)).foregroundStyle(.secondary)
            Button("Resume") { withAnimation { game.resume() } }
                .buttonStyle(.borderedProminent)
                .tint(.purple)
                .font(.headline)
            Button("Restart") { withAnimation { game.restart() } }
                .buttonStyle(.bordered)
                .tint(.purple)
            Button("Quit to Library") {
                game.persist()
                dismiss()
            }
        }
        .padding(32)
        .transition(.opacity)
    }

    private func endCard(_ engine: CatHatchEngine) -> some View {
        VStack(spacing: 12) {
            if engine.isWon {
                CatFigure(color: 3).frame(width: 64, height: 64)
                Text("All Cats Home!").font(.largeTitle.bold())
                Text("\(engine.difficulty.title) · \(clockText(engine.timeLeft)) to spare").foregroundStyle(.secondary)
            } else {
                Text("Time's Up").font(.largeTitle.bold())
                Text("\(engine.dropped)/\(engine.totalCats) cats dropped").font(.headline.monospacedDigit())
                Button("Try This Board Again") { withAnimation { game.restart() } }
                    .buttonStyle(.bordered)
                    .tint(.purple)
            }
            Button("Play Again") { game.newGame(engine.difficulty) }
                .buttonStyle(.borderedProminent)
                .tint(.purple)
            Button("Change Difficulty") { game.abandon() }
        }
        .padding(32)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 24))
        .shadow(radius: 20)
        .padding()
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
                RoundedRectangle(cornerRadius: 14).fill(Color(red: 0.98, green: 0.92, blue: 0.84))
                Canvas { ctx, _ in
                    // A soft checker, like floor tiles.
                    for r in 0..<engine.size {
                        for c in 0..<engine.size where (r + c) % 2 == 1 {
                            ctx.fill(Path(CGRect(x: CGFloat(c) * s, y: CGFloat(r) * s, width: s, height: s)),
                                     with: .color(Color(red: 0.93, green: 0.85, blue: 0.75).opacity(0.7)))
                        }
                    }
                    for w in engine.walls {
                        let rect = CGRect(x: CGFloat(w.col) * s, y: CGFloat(w.row) * s, width: s, height: s).insetBy(dx: s * 0.04, dy: s * 0.04)
                        let p = Path(roundedRect: rect, cornerRadius: s * 0.16)
                        ctx.fill(p, with: .linearGradient(Gradient(colors: [Color(white: 0.55), Color(white: 0.38)]),
                                                          startPoint: rect.origin, endPoint: CGPoint(x: rect.maxX, y: rect.maxY)))
                        ctx.stroke(p, with: .color(.black.opacity(0.3)), lineWidth: 1.5)
                    }
                }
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

/// A Block: a chunky colored frame around a dark hatch, with its color's mark
/// and a badge with how many more Cats it takes.
struct BlockArt: View {
    let block: CatHatchEngine.Block
    let unit: CGFloat
    let lifted: Bool

    var body: some View {
        let color = CatHatchView.paint(block.color)
        let cells = Set(block.shape)
        ZStack(alignment: .topLeading) {
            Canvas { ctx, _ in
                let s = unit
                // Each cell grows to meet its neighbors, so the Block reads as one piece.
                func rect(_ c: CatHatchEngine.Cell, inset: CGFloat) -> CGRect {
                    var r = CGRect(x: CGFloat(c.col) * s, y: CGFloat(c.row) * s, width: s, height: s)
                    let left = cells.contains(.init(c.row, c.col - 1)) ? -inset : inset
                    let right = cells.contains(.init(c.row, c.col + 1)) ? -inset : inset
                    let top = cells.contains(.init(c.row - 1, c.col)) ? -inset : inset
                    let bottom = cells.contains(.init(c.row + 1, c.col)) ? -inset : inset
                    r.origin.x += left; r.size.width -= left + right
                    r.origin.y += top; r.size.height -= top + bottom
                    return r
                }
                // Merged into one outline each, so no seams show between cells.
                var outer = Path()
                var inner = Path()
                for c in block.shape {
                    outer = outer.union(Path(roundedRect: rect(c, inset: s * 0.05), cornerRadius: s * 0.18))
                    inner = inner.union(Path(roundedRect: rect(c, inset: s * 0.2), cornerRadius: s * 0.12))
                }
                ctx.fill(outer, with: .color(color.darker(0.25)))
                var top = ctx
                top.translateBy(x: 0, y: -s * 0.04)
                top.fill(outer, with: .color(color))
                top.fill(inner, with: .color(color.darker(0.55)))
                top.stroke(inner, with: .color(.black.opacity(0.25)), lineWidth: 1.5)
            }
            ForEach(block.shape, id: \.self) { c in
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
                    .offset(x: CGFloat(first.col) * unit + unit * 0.02, y: CGFloat(first.row) * unit - unit * 0.02)
            }
        }
        .scaleEffect(lifted ? 1.04 : 1)
        .shadow(color: .black.opacity(lifted ? 0.35 : 0.15), radius: lifted ? 6 : 2, y: lifted ? 4 : 1)
    }
}

/// A round, sitting cat in one of the Cat Hatch colors, with its color's mark on the tummy.
struct CatFigure: View {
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
                Image(systemName: CatHatchView.mark(color))
                    .font(.system(size: g.size.width * 0.2))
                    .foregroundStyle(fur.darker(0.3))
                    .position(x: g.size.width * 0.5, y: g.size.height * 0.77)
            }
        }
        .accessibilityHidden(true)
    }
}

#Preview {
    NavigationStack { CatHatchView() }
}

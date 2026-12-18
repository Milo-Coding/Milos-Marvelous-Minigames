import SwiftUI

struct SandFallView: View {
    typealias Engine = SandFallEngine

    @State private var game = SandFallGame()
    @State private var confirmAbandon = false
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dismiss) private var dismiss

    static let tint = Color.orange

    var body: some View {
        Group {
            if let engine = game.engine {
                playing(engine)
            } else {
                PuzzleSetupView(
                    gameID: SandFallGame.gameID,
                    rules: "Pieces of colored sand fall into the well. Drag sideways to move, tap to turn, drag down to drop faster, or flick down to drop at once. A landed piece crumbles into sand. When one color's sand reaches from the left wall to the right wall, all of it clears. Clearing more bands from one piece multiplies their points. Every 5 bands the pieces fall faster. Easy uses 3 colors, Medium 4 and Hard 5.\n\n" + bestScoresLine(SandFallGame.gameID),
                    savedSummary: game.pendingSave.map { "\($0.difficulty.title) · Score \($0.score) · Level \($0.level)" },
                    startNeedsConfirmation: game.newGameNeedsConfirmation,
                    onResume: game.resumeSave,
                    onStart: { game.abandon(); game.newGame($0) }
                )
            }
        }
        .navigationTitle("Sand Fall")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let engine = game.engine {
                if !engine.isOver && !game.isPaused {
                    Button("Pause", systemImage: "pause.fill") { withAnimation { game.pause() } }
                }
                Button("New Game") {
                    if game.newGameNeedsConfirmation {
                        game.pause()
                        confirmAbandon = true
                    } else {
                        game.abandon()
                    }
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
            game.persist()
        }
        .onChange(of: scenePhase) { _, phase in
            game.isOnScreen = phase == .active
            if phase != .active { game.pause() }
        }
    }

    private func playing(_ engine: Engine) -> some View {
        VStack(spacing: 12) {
            header(engine)
            GeometryReader { geo in
                let side: CGFloat = 76
                let cell = floor(min((geo.size.width - side - 12) / CGFloat(Engine.columns),
                                     geo.size.height / CGFloat(Engine.rows)))
                HStack(alignment: .top, spacing: 12) {
                    well(engine, cell: cell)
                    nextPanel(engine, width: side)
                }
                .frame(width: geo.size.width, height: geo.size.height)
            }
        }
        .padding()
        .sensoryFeedback(.impact(weight: .light), trigger: engine.locked)
        .sensoryFeedback(.impact(weight: .heavy), trigger: engine.bands)
        .sensoryFeedback(.error, trigger: engine.isOver) { _, over in over }
        .overlay {
            if game.isPaused && !engine.isOver {
                pauseCard(engine)
            } else if engine.isOver {
                ScoreCardView(title: "Game Over", score: engine.score, best: game.shownBest,
                              isNewBest: game.isNewBest,
                              detail: "Level \(engine.level) · \(plural(engine.bands, "band"))",
                              tint: Self.tint,
                              onPlayAgain: { game.newGame(engine.difficulty) },
                              onBack: { dismiss() })
                    .transition(.scale.combined(with: .opacity))
            }
        }
        .animation(.spring(duration: 0.35), value: engine.isOver)
    }

    private func header(_ engine: Engine) -> some View {
        HStack(alignment: .bottom) {
            stat("Score", "\(engine.score)", big: true)
            Spacer()
            stat("Level", "\(engine.level)")
            Spacer()
            stat("Bands", "\(engine.bands)")
            Spacer()
            stat("Best · \(engine.difficulty.title)", "\(game.shownBest)")
        }
        .accessibilityElement(children: .combine)
    }

    private func stat(_ label: String, _ value: String, big: Bool = false) -> some View {
        VStack(alignment: big ? .leading : .center) {
            Text(label).font(.caption).foregroundStyle(.secondary)
            Text(value)
                .font((big ? Font.title : .title3).bold().monospacedDigit())
                .contentTransition(.numericText())
        }
    }

    // MARK: - Well

    private func well(_ engine: Engine, cell: CGFloat) -> some View {
        let width = cell * CGFloat(Engine.columns), height = cell * CGFloat(Engine.rows)
        let grain = cell / CGFloat(Engine.grainsPerCell)
        return ZStack(alignment: .topLeading) {
            if let image = SandImage.make(engine) {
                Image(decorative: image, scale: 1)
                    .interpolation(.none)
                    .resizable()
                    .frame(width: width, height: height)
            }
            if !engine.isOver {
                // A light outline marks the piece that's still falling.
                Canvas { ctx, _ in
                    for b in engine.active.blocks {
                        let rect = CGRect(x: CGFloat(b.col) * cell, y: CGFloat(b.y) * grain, width: cell, height: cell)
                        ctx.stroke(Path(rect.insetBy(dx: 0.75, dy: 0.75)), with: .color(.white.opacity(0.55)), lineWidth: 1.5)
                    }
                }
                .frame(width: width, height: height)
                .allowsHitTesting(false)
            }
            if let flash = game.flash {
                ZStack {
                    BandFlash(grains: flash.grains, grain: grain)
                    PopupText(text: flash.chain > 1 ? "+\(flash.points)  ×\(flash.chain)" : "+\(flash.points)")
                }
                .frame(width: width, height: height)
                .id(flash.id)
            }
        }
        .frame(width: width, height: height)
        .clipped()
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.secondary.opacity(0.12)).padding(-4))
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { game.swipeChanged($0.translation, cell: cell) }
                .onEnded { game.swipeEnded($0.translation, velocity: $0.velocity) }
        )
        .accessibilityElement()
        .accessibilityLabel("Well")
        .accessibilityHint("Drag sideways to move, tap to turn, flick down to drop")
        .accessibilityAction(named: "Move left") { game.move(by: -1) }
        .accessibilityAction(named: "Move right") { game.move(by: 1) }
        .accessibilityAction(named: "Turn") { game.rotate() }
        .accessibilityAction(named: "Drop") { game.hardDrop() }
    }

    // MARK: - Next

    private func nextPanel(_ engine: Engine, width: CGFloat) -> some View {
        VStack(spacing: 16) {
            VStack(spacing: 10) {
                Text("Next").font(.caption.bold()).foregroundStyle(.secondary)
                ForEach(Array(engine.next.enumerated()), id: \.offset) { i, next in
                    SandPiecePreview(next: next, cell: i == 0 ? 13 : 10)
                        .frame(width: width - 12, height: i == 0 ? 36 : 28)
                }
            }
            .padding(.vertical, 8)
            .frame(width: width)
            .background(RoundedRectangle(cornerRadius: 10).fill(Color.secondary.opacity(0.12)))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Next: " + engine.next.map { "\(SandImage.colorName($0.color)) \($0.kind)" }.joined(separator: ", "))
            Spacer(minLength: 0)
        }
    }

    // MARK: - Pause

    /// Covers the Well so a paused game can't be studied.
    private func pauseCard(_ engine: Engine) -> some View {
        ZStack {
            Rectangle().fill(.background).ignoresSafeArea()
            VStack(spacing: 14) {
                Image(systemName: "pause.circle.fill").font(.system(size: 56)).foregroundStyle(Self.tint)
                Text("Paused").font(.largeTitle.bold())
                Text("\(engine.difficulty.title) · Score \(engine.score) · Level \(engine.level)")
                    .foregroundStyle(.secondary)
                Button("Resume") { withAnimation { game.resume() } }
                    .buttonStyle(.borderedProminent)
                    .tint(Self.tint)
                    .font(.headline)
                Button("Quit to Library") {
                    game.persist()
                    dismiss()
                }
            }
            .padding(32)
        }
        .transition(.opacity)
    }
}

/// Draws the sand, one pixel a grain, for scaling up without smoothing.
/// Each color also has its own texture so colors can be told apart without
/// relying on hue alone.
enum SandImage {
    /// RGB for sand colors 1…5: red, yellow, blue, green, purple.
    static let rgb: [(Double, Double, Double)] = [
        (0.93, 0.33, 0.35), (0.98, 0.80, 0.22), (0.28, 0.56, 0.96),
        (0.40, 0.78, 0.32), (0.68, 0.43, 0.93),
    ]

    static func colorName(_ color: UInt8) -> String {
        ["red", "yellow", "blue", "green", "purple"][Int(color) - 1]
    }

    static func color(_ color: UInt8) -> Color {
        let c = rgb[Int(color) - 1]
        return Color(red: c.0, green: c.1, blue: c.2)
    }

    /// Whether the color's texture darkens this grain: red is plain, yellow
    /// dotted, blue diagonal, green striped, purple checked.
    static func textured(_ color: UInt8, x: Int, y: Int) -> Bool {
        switch color {
        case 2: x % 3 == 1 && y % 3 == 1
        case 3: (x + y) % 4 == 0
        case 4: y % 3 == 0
        case 5: (x / 2 + y / 2) % 2 == 0
        default: false
        }
    }

    /// One grain's RGBA bytes.
    static func pixel(color: UInt8, shade: UInt8, x: Int, y: Int) -> (UInt8, UInt8, UInt8) {
        let c = rgb[Int(color) - 1]
        var f = 0.84 + 0.06 * Double(shade)
        if textured(color, x: x, y: y) { f *= 0.74 }
        return (UInt8(min(255, c.0 * f * 255)), UInt8(min(255, c.1 * f * 255)), UInt8(min(255, c.2 * f * 255)))
    }

    static func make(_ engine: SandFallEngine) -> CGImage? {
        let w = SandFallEngine.width, h = SandFallEngine.height, n = SandFallEngine.grainsPerCell
        var bytes = [UInt8](repeating: 0, count: w * h * 4)
        func put(_ x: Int, _ y: Int, _ color: UInt8, _ shade: UInt8) {
            let (r, g, b) = pixel(color: color, shade: shade, x: x, y: y)
            let i = (y * w + x) * 4
            bytes[i] = r; bytes[i + 1] = g; bytes[i + 2] = b; bytes[i + 3] = 255
        }
        for (i, grain) in engine.grains.enumerated() where grain != 0 {
            put(i % w, i / w, SandFallEngine.color(of: grain), SandFallEngine.shade(of: grain))
        }
        if !engine.isOver {
            for block in engine.active.blocks {
                for y in max(0, block.y)..<max(0, block.y + n) {
                    for x in (block.col * n)..<(block.col * n + n) {
                        put(x, y, engine.active.color, UInt8((x &* 7 &+ y &* 13) & 3))
                    }
                }
            }
        }
        guard let provider = CGDataProvider(data: Data(bytes) as CFData) else { return nil }
        return CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4,
                       space: CGColorSpaceCreateDeviceRGB(),
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }
}

/// A waiting piece drawn small, in its sand color and texture.
struct SandPiecePreview: View {
    let next: SandFallEngine.Next
    let cell: CGFloat

    var body: some View {
        let cells = next.kind.spawnCells
        let minR = cells.map(\.row).min()!, minC = cells.map(\.col).min()!
        let w = CGFloat(cells.map(\.col).max()! - minC + 1), h = CGFloat(cells.map(\.row).max()! - minR + 1)
        Canvas { ctx, _ in
            for c in cells {
                let rect = CGRect(x: CGFloat(c.col - minC) * cell, y: CGFloat(c.row - minR) * cell, width: cell, height: cell)
                    .insetBy(dx: 0.5, dy: 0.5)
                ctx.fill(Path(rect), with: .color(SandImage.color(next.color)))
                // A few texture grains so the preview matches the sand.
                let g = cell / 4
                for gy in 0..<4 {
                    for gx in 0..<4 where SandImage.textured(next.color, x: gx, y: gy) {
                        ctx.fill(Path(CGRect(x: rect.minX + CGFloat(gx) * g, y: rect.minY + CGFloat(gy) * g, width: g, height: g)),
                                 with: .color(.black.opacity(0.22)))
                    }
                }
            }
        }
        .frame(width: w * cell, height: h * cell)
    }
}

/// Cleared sand flashing white, then gone.
struct BandFlash: View {
    let grains: [Int]
    let grain: CGFloat
    @State private var gone = false

    var body: some View {
        Canvas { ctx, _ in
            var path = Path()
            for i in grains {
                let x = i % SandFallEngine.width, y = i / SandFallEngine.width
                path.addRect(CGRect(x: CGFloat(x) * grain, y: CGFloat(y) * grain, width: grain + 0.5, height: grain + 0.5))
            }
            ctx.fill(path, with: .color(.white))
        }
        .shadow(color: .white, radius: 6)
        .opacity(gone ? 0 : 0.95)
        .onAppear { withAnimation(.easeOut(duration: 0.45)) { gone = true } }
        .allowsHitTesting(false)
    }
}

#Preview {
    NavigationStack { SandFallView() }
}

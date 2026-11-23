import SwiftUI

struct AntArtView: View {
    @State private var game = AntArtGame()
    @State private var confirmAbandon = false
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        Group {
            if let engine = game.engine {
                AntArtBoard(game: game, engine: engine)
            } else if game.isDealing {
                ProgressView("Drawing a picture…")
            } else {
                PuzzleSetupView(
                    gameID: AntArtGame.gameID,
                    rules: "Tap a stack and ants carry its top cubes of one color up to the picture. The picture fills one row at a time from the bottom, and only that row takes cubes. Cubes it can't use yet wait in the 5 spots below and move in by themselves once their color is needed. If those spots are full and no stack has a cube the row needs, the game is lost.",
                    savedSummary: game.pendingSave.map { "\($0.difficulty.title) · \($0.subject) · \($0.cubesLeft) cubes to go" },
                    startNeedsConfirmation: game.newGameNeedsConfirmation,
                    onResume: game.resumeSave,
                    onStart: { game.abandon(); game.newGame($0) }
                )
            }
        }
        .navigationTitle("Ant Art")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if game.engine != nil {
                Button("New Game") {
                    if game.newGameNeedsConfirmation { confirmAbandon = true } else { game.abandon() }
                }
            }
        }
        .confirmationDialog("Abandon current game?", isPresented: $confirmAbandon, titleVisibility: .visible) {
            Button("Abandon Game", role: .destructive) { game.abandon() }
        }
        .onAppear { game.loadSave() }
        .onDisappear { game.persist() }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { game.persist() }
        }
    }
}

extension AntArtEngine.RGB {
    var color: Color { Color(red: r, green: g, blue: b) }
}

struct AntArtBoard: View {
    let game: AntArtGame
    let engine: AntArtEngine

    @State private var pictureFrame: CGRect = .zero
    @State private var stackFrames: [Int: CGRect] = [:]
    @State private var waitingFrames: [Int: CGRect] = [:]

    private static let space = "antArt"
    /// Cubes shown per Stack; deeper ones are counted instead.
    private static let shownCubes = 6

    var body: some View {
        VStack(spacing: 14) {
            HStack {
                Text(engine.subject).font(.title)
                Spacer()
                Text("\(engine.cubesLeft) cubes to go")
                    .font(.headline.monospacedDigit())
                    .contentTransition(.numericText())
                    .foregroundStyle(.secondary)
            }
            picture
            waitingArea
            stacks
            Spacer(minLength: 0)
        }
        .padding()
        .coordinateSpace(.named(Self.space))
        .overlay(alignment: .topLeading) {
            ForEach(game.ants) { ant in
                if let from = stackFrames[ant.trip.from], let to = destination(ant.trip.to) {
                    MarchingAnt(color: engine.palette[ant.trip.color].color, from: CGPoint(x: from.midX, y: from.minY), to: to, delay: ant.delay)
                }
            }
            .allowsHitTesting(false)
        }
        .sensoryFeedback(.impact(weight: .light), trigger: engine.taps)
        .sensoryFeedback(.success, trigger: engine.currentRow)
        .overlay {
            if engine.isFinished { endCard }
        }
    }

    private func destination(_ landing: AntArtEngine.Landing) -> CGPoint? {
        switch landing {
        case let .picture(p):
            guard pictureFrame != .zero else { return nil }
            let cell = pictureFrame.width / CGFloat(engine.size)
            return CGPoint(x: pictureFrame.minX + (CGFloat(p % engine.size) + 0.5) * cell,
                           y: pictureFrame.minY + (CGFloat(p / engine.size) + 0.5) * cell)
        case let .waiting(w):
            return waitingFrames[w].map { CGPoint(x: $0.midX, y: $0.midY) }
        }
    }

    private var picture: some View {
        Canvas { ctx, size in
            let cell = size.width / CGFloat(engine.size)
            let row = engine.currentRow
            for i in engine.target.indices {
                guard let c = engine.target[i] else { continue }
                let rect = CGRect(x: CGFloat(i % engine.size) * cell, y: CGFloat(i / engine.size) * cell, width: cell, height: cell)
                let color = engine.palette[c].color
                if engine.filled[i] {
                    ctx.fill(Path(rect.insetBy(dx: 0.5, dy: 0.5)), with: .color(color))
                } else {
                    let active = i / engine.size == row
                    ctx.fill(Path(rect.insetBy(dx: 0.5, dy: 0.5)), with: .color(color.opacity(active ? 0.45 : 0.25)))
                    if active {
                        ctx.stroke(Path(rect.insetBy(dx: 1, dy: 1)), with: .color(color), lineWidth: 1.5)
                    }
                }
            }
            if let row {
                let y = (CGFloat(row) + 0.5) * cell
                ctx.fill(Path(ellipseIn: CGRect(x: -cell * 0.9, y: y - cell * 0.25, width: cell * 0.5, height: cell * 0.5)), with: .color(.primary.opacity(0.5)))
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .padding(.horizontal, 8)
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(Self.space)) } action: { pictureFrame = $0 }
        .animation(.easeOut(duration: 0.2), value: engine.filled)
        .accessibilityElement()
        .accessibilityLabel("Picture of \(engine.subject), \(engine.cubesLeft) cubes to go")
    }

    private var waitingArea: some View {
        HStack(spacing: 8) {
            ForEach(0..<AntArtEngine.waitingSpots, id: \.self) { w in
                RoundedRectangle(cornerRadius: 6)
                    .strokeBorder(.secondary.opacity(0.5), style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                    .overlay {
                        if let c = engine.waiting[w] {
                            CubeView(color: engine.palette[c].color).padding(4)
                                .transition(.scale.combined(with: .opacity))
                        }
                    }
                    .frame(width: 34, height: 34)
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(Self.space)) } action: { waitingFrames[w] = $0 }
            }
        }
        .animation(.spring(duration: 0.3), value: engine.waiting)
        .accessibilityElement()
        .accessibilityLabel("Waiting area, \(engine.waiting.count { $0 != nil }) of \(AntArtEngine.waitingSpots) spots used")
    }

    private var stacks: some View {
        HStack(alignment: .bottom, spacing: 6) {
            ForEach(engine.stacks.indices, id: \.self) { s in
                stack(s)
            }
        }
    }

    private func stack(_ s: Int) -> some View {
        let cubes = engine.stacks[s]
        let shown = Array(cubes.suffix(Self.shownCubes))
        let usable = engine.canTap(s)
        let fitsRow = engine.topRun(s).map { engine.slot(for: $0.color) != nil } ?? false
        return VStack(spacing: 2) {
            Text(cubes.count > Self.shownCubes ? "+\(cubes.count - Self.shownCubes)" : " ")
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.secondary)
            ForEach(Array(shown.enumerated().reversed()), id: \.offset) { _, c in
                CubeView(color: engine.palette[c].color).frame(height: 22)
            }
        }
        .frame(maxWidth: .infinity, minHeight: CGFloat(Self.shownCubes) * 24 + 16, alignment: .bottom)
        .padding(4)
        .background(RoundedRectangle(cornerRadius: 8).fill(fitsRow ? Color.green.opacity(0.12) : Color(.secondarySystemBackground)))
        .opacity(usable || cubes.isEmpty ? 1 : 0.45)
        .contentShape(Rectangle())
        .onTapGesture { withAnimation(.spring(duration: 0.3)) { game.tap(s) } }
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(Self.space)) } action: { stackFrames[s] = $0 }
        .animation(.spring(duration: 0.3), value: cubes)
        .accessibilityElement()
        .accessibilityLabel("Stack \(s + 1), \(cubes.count) cubes")
        .accessibilityAddTraits(usable ? .isButton : [])
    }

    private var endCard: some View {
        VStack(spacing: 12) {
            Text(engine.isWon ? "Masterpiece!" : "Stuck!").font(.largeTitle.bold())
            if engine.isWon {
                Text(engine.subject).font(.system(size: 64))
                Text("\(engine.taps) taps").foregroundStyle(.secondary)
            } else {
                Text("The waiting spots are full.").foregroundStyle(.secondary)
            }
            Button("Play Again") { game.newGame(engine.difficulty) }
                .buttonStyle(.borderedProminent)
                .tint(.brown)
            Button("Change Difficulty") { game.abandon() }
        }
        .padding(32)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 24))
        .shadow(radius: 20)
    }
}

struct CubeView: View {
    let color: Color

    var body: some View {
        RoundedRectangle(cornerRadius: 4)
            .fill(color.gradient)
            .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(.white.opacity(0.35), lineWidth: 1))
            .aspectRatio(1, contentMode: .fit)
    }
}

/// An Ant carrying a Cube from a Stack to its landing spot.
struct MarchingAnt: View {
    let color: Color
    let from: CGPoint
    let to: CGPoint
    let delay: Double

    @State private var arrived = false

    var body: some View {
        HStack(spacing: -2) {
            Text("🐜").font(.system(size: 16))
            RoundedRectangle(cornerRadius: 2).fill(color).frame(width: 9, height: 9)
        }
        .position(arrived ? to : from)
        .opacity(arrived ? 0 : 1)
        .onAppear {
            withAnimation(.easeInOut(duration: 0.55).delay(delay)) { arrived = true }
        }
    }
}

#Preview {
    NavigationStack { AntArtView() }
}

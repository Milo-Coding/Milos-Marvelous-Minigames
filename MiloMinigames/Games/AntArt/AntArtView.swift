import SwiftUI

struct AntArtView: View {
    @State private var game = AntArtGame()
    @State private var isPaused = false
    @State private var confirmAbandon = false
    @Environment(\.scenePhase) private var scenePhase

    static let rules = "Clear the whole picture. Tap the front stack in a lane to send it to one of the 5 waiting spots. Its ants then carry off pixels of its color, one each, until its counter reaches zero and the spot frees up. Ants can only reach pixels on the outside of what's left, so peel the picture from the outside in. If all 5 spots are full and none can reach its color, the game is lost."

    var body: some View {
        Group {
            if let engine = game.engine {
                AntArtBoard(game: game, engine: engine)
            } else if game.isDealing {
                ProgressView("Drawing a picture…")
            } else {
                PuzzleSetupView(
                    gameID: AntArtGame.gameID,
                    rules: Self.rules,
                    savedSummary: game.pendingSave.map { "\($0.difficulty.title) · \($0.subject) · \($0.pixelsLeft) pixels left" },
                    startNeedsConfirmation: game.newGameNeedsConfirmation,
                    onResume: game.resumeSave,
                    onStart: { game.abandon(); game.newGame($0) }
                )
            }
        }
        .navigationTitle("Ant Art")
        .navigationBarTitleDisplayMode(.inline)
        .pauseMenu(isPaused: $isPaused, canPause: game.engine.map { !$0.isFinished } ?? false, tint: .brown,
                   summary: game.engine.map { "\($0.subject) · \($0.pixelsLeft) pixels left" } ?? "", rules: Self.rules, onRestart: { if let d = game.engine?.difficulty { game.newGame(d) } }, restartLosesRun: true)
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
        .onAppear {
            game.loadSave()
            game.isOnScreen = scenePhase == .active
        }
        .onChange(of: isPaused) { _, paused in game.isOnScreen = !paused && scenePhase == .active }
        .onDisappear {
            game.isOnScreen = false
            game.persist()
        }
        .onChange(of: scenePhase) { _, phase in
            game.isOnScreen = phase == .active && !isPaused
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
    @State private var spotFrames: [Int: CGRect] = [:]
    @State private var boardWidth: CGFloat = 0

    private static let space = "antArt"
    /// Stacks shown behind the front one in each Lane.
    private static let shownBehind = 2

    var body: some View {
        VStack(spacing: 14) {
            HStack {
                Text(engine.subject).font(.title)
                Spacer()
                Text("\(engine.pixelsLeft) pixels left")
                    .font(.headline.monospacedDigit())
                    .contentTransition(.numericText())
                    .foregroundStyle(.secondary)
            }
            picture
            waitingArea
            lanes
            Spacer(minLength: 0)
        }
        .padding()
        .coordinateSpace(.named(Self.space))
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { boardWidth = $0 }
        .overlay(alignment: .topLeading) {
            ForEach(game.ants) { ant in
                if let from = spotFrames[ant.take.spot], pictureFrame != .zero {
                    let to = pixelCenter(ant.take.pixel)
                    MarchingAnt(color: engine.palette[ant.take.color].color,
                                from: CGPoint(x: from.midX, y: from.minY),
                                to: to,
                                exit: CGPoint(x: ant.exitsLeft ? -30 : boardWidth + 30, y: to.y),
                                pixel: pictureFrame.width / CGFloat(engine.size))
                }
            }
            .allowsHitTesting(false)
        }
        .sensoryFeedback(.impact(weight: .light), trigger: engine.taps)
        .overlay {
            if engine.isFinished && game.ants.isEmpty {
                endCard.transition(.scale(scale: 0.6).combined(with: .opacity))
            }
        }
        .animation(.spring(duration: 0.5, bounce: 0.4), value: engine.isFinished && game.ants.isEmpty)
    }

    private func pixelCenter(_ p: Int) -> CGPoint {
        let cell = pictureFrame.width / CGFloat(engine.size)
        return CGPoint(x: pictureFrame.minX + (CGFloat(p % engine.size) + 0.5) * cell,
                       y: pictureFrame.minY + (CGFloat(p / engine.size) + 0.5) * cell)
    }

    /// Pixels still there are solid; carried-off ones leave a faint outline.
    private var picture: some View {
        Canvas { ctx, size in
            let cell = size.width / CGFloat(engine.size)
            for i in engine.target.indices {
                guard let c = engine.target[i] else { continue }
                let rect = CGRect(x: CGFloat(i % engine.size) * cell, y: CGFloat(i / engine.size) * cell, width: cell, height: cell)
                let color = engine.palette[c].color
                if !engine.removed[i] || game.claimed.contains(i) {
                    ctx.fill(Path(rect), with: .color(color))
                } else {
                    ctx.stroke(Path(rect.insetBy(dx: 0.5, dy: 0.5)), with: .color(color.opacity(0.22)), lineWidth: 0.75)
                }
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(Self.space)) } action: { pictureFrame = $0 }
        .accessibilityElement()
        .accessibilityLabel("Picture of \(engine.subject), \(engine.pixelsLeft) pixels left")
    }

    private var waitingArea: some View {
        HStack(spacing: 8) {
            ForEach(0..<AntArtEngine.waitingSpots, id: \.self) { w in
                RoundedRectangle(cornerRadius: 10)
                    .strokeBorder(.secondary.opacity(0.5), style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                    .overlay {
                        if let stack = engine.waiting[w] {
                            StackView(color: engine.palette[stack.color].color, count: stack.count, big: true)
                                .opacity(engine.canWork(stack.color) ? 1 : 0.5)
                                .padding(3)
                                .transition(.scale.combined(with: .opacity))
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 52)
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(Self.space)) } action: { spotFrames[w] = $0 }
            }
        }
        .animation(.spring(duration: 0.3), value: engine.waiting.map { $0?.color })
        .accessibilityElement()
        .accessibilityLabel("Waiting area, \(engine.waiting.count { $0 != nil }) of \(AntArtEngine.waitingSpots) spots used")
    }

    private var lanes: some View {
        HStack(alignment: .top, spacing: 10) {
            ForEach(engine.lanes.indices, id: \.self) { lane(engine.lanes[$0], index: $0) }
        }
        .animation(.spring(duration: 0.3), value: engine.lanes)
    }

    private func lane(_ stacks: [AntArtEngine.Stack], index: Int) -> some View {
        let canTap = engine.canTap(index)
        return VStack(spacing: 6) {
            if let front = stacks.first {
                StackView(color: engine.palette[front.color].color, count: front.count, big: true)
                    .frame(height: 52)
                    .opacity(canTap ? 1 : 0.6)
                    .contentShape(Rectangle())
                    .onTapGesture { withAnimation(.spring(duration: 0.3)) { game.tap(index) } }
                    .accessibilityElement()
                    .accessibilityLabel("Lane \(index + 1), \(front.count) pixels")
                    .accessibilityAddTraits(canTap ? .isButton : [])
            } else {
                RoundedRectangle(cornerRadius: 10).fill(Color(.secondarySystemBackground)).frame(height: 52)
            }
            ForEach(Array(stacks.dropFirst().prefix(Self.shownBehind).enumerated()), id: \.offset) { _, s in
                StackView(color: engine.palette[s.color].color, count: s.count, big: false)
                    .frame(height: 30)
                    .padding(.horizontal, 8)
                    .opacity(0.65)
            }
            if stacks.count > 1 + Self.shownBehind {
                Text("+\(stacks.count - 1 - Self.shownBehind)").font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity)
    }

    private var endCard: some View {
        VStack(spacing: 12) {
            if engine.isWon {
                Text(engine.subject).font(.system(size: 96))
                Text("Cleared!").font(.largeTitle.bold())
            } else {
                Text("Stuck!").font(.largeTitle.bold())
                Text("Every waiting spot is full and none can reach its color.")
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
            }
            Button("Play Again") { game.newGame(engine.difficulty) }
                .buttonStyle(.borderedProminent)
                .tint(.brown)
            Button("Change Difficulty") { game.abandon() }
        }
        .padding(32)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 24))
        .shadow(radius: 20)
        .padding()
    }
}

/// A Stack: one color with how many pixels it still has to carry off.
struct StackView: View {
    let color: Color
    let count: Int
    let big: Bool

    var body: some View {
        RoundedRectangle(cornerRadius: big ? 10 : 6)
            .fill(color.gradient)
            .overlay(RoundedRectangle(cornerRadius: big ? 10 : 6).strokeBorder(.white.opacity(0.35), lineWidth: 1))
            .overlay {
                Text("×\(count)")
                    .font((big ? Font.headline : .caption).bold().monospacedDigit())
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.6), radius: 1.5)
                    .contentTransition(.numericText())
            }
    }
}

/// An Ant walking from its spot to a pixel, then carrying it off screen.
struct MarchingAnt: View {
    let color: Color
    let from: CGPoint
    let to: CGPoint
    let exit: CGPoint
    let pixel: CGFloat

    @State private var stage = 0

    var body: some View {
        HStack(spacing: -1) {
            Text("🐜").font(.system(size: 13))
            Rectangle()
                .fill(color)
                .frame(width: max(pixel, 6), height: max(pixel, 6))
                .overlay(Rectangle().strokeBorder(.black.opacity(0.25), lineWidth: 0.5))
                .opacity(stage == 2 ? 1 : 0)
        }
        .position(stage == 0 ? from : stage == 1 ? to : exit)
        .onAppear {
            withAnimation(.easeOut(duration: AntArtGame.fetchTime)) { stage = 1 }
            Task {
                try? await Task.sleep(for: .seconds(AntArtGame.fetchTime))
                withAnimation(.easeIn(duration: AntArtGame.carryTime)) { stage = 2 }
            }
        }
    }
}

#Preview {
    NavigationStack { AntArtView() }
}

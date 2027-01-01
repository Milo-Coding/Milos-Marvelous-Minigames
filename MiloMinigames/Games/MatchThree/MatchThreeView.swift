import SwiftUI

struct MatchThreeView: View {
    @State private var game = MatchThreeGame()
    @State private var isPaused = false
    @State private var confirmMode: MatchThreeMode?
    @State private var confirmEnd = false
    @Environment(\.scenePhase) private var scenePhase

    static let rules = """
        Swap two neighboring gems to line up three or more of a kind. They clear, and the gems above fall. If the fall makes another match, that's a Cascade, and each one multiplies its points.

        Bigger matches make Powerups: a Row Clearer, a Column Clearer, a Bomb or a Color Clearer. Match one to set it off.

        Reach the target score before you run out of moves, or play Unlimited with no target at all.
        """

    var body: some View {
        Group {
            if let engine = game.engine {
                playing(engine)
            } else {
                modePicker
            }
        }
        .navigationTitle("Match Three")
        .navigationBarTitleDisplayMode(.inline)
        .pauseMenu(isPaused: $isPaused, canPause: game.engine.map { !$0.isFinished } == true && !game.runEnded && !game.isAnimating, tint: .purple,
                   summary: game.engine.map { "Score \($0.score.formatted())" } ?? "", rules: Self.rules,
                   onRestart: { if let e = game.engine { game.newGame(e.isUnlimited ? .unlimited : .standard(e.difficulty)) } },
                   restartLosesRun: true)
        .toolbar {
            if let engine = game.engine {
                if engine.isUnlimited && !game.runEnded {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("End Game") { confirmEnd = true }
                            .disabled(game.isAnimating)
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu("New Game") {
                        ForEach(MatchThreeMode.all) { mode in
                            Button(mode.title) { requestNewGame(mode) }
                        }
                    }
                }
            }
        }
        .sensoryFeedback(.impact(weight: .light), trigger: game.displayedScore)
        .sensoryFeedback(.error, trigger: game.rejectedSwap) { _, new in new != nil }
        .sensoryFeedback(trigger: game.cascadeCallout) { _, new in
            // Stronger buzz the longer the cascade runs.
            new.map { .impact(weight: .heavy, intensity: min(1, 0.4 + 0.15 * Double($0.multiplier))) }
        }
        .confirmationDialog(
            "Abandon current game?",
            isPresented: Binding(get: { confirmMode != nil }, set: { if !$0 { confirmMode = nil } }),
            titleVisibility: .visible,
            presenting: confirmMode
        ) { mode in
            Button("Start New \(mode.title) Game", role: .destructive) { game.newGame(mode) }
        } message: { _ in
            Text("Your current score and moves will be lost.")
        }
        .onAppear { game.loadSave() }
        .onDisappear { game.persist() }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { game.persist() }
        }
    }

    private func requestNewGame(_ mode: MatchThreeMode) {
        if game.newGameNeedsConfirmation {
            confirmMode = mode
        } else {
            game.newGame(mode)
        }
    }

    private func resumeSummary(_ save: MatchThreeEngine) -> String {
        save.isUnlimited
            ? "Unlimited · \(save.score.formatted()) pts · \(movesText(save.movesPlayed))"
            : "\(save.difficulty.title) · \(save.score.formatted()) pts · \(save.movesLeft) moves left"
    }

    private func movesText(_ n: Int) -> String {
        n == 1 ? "1 move" : "\(n) moves"
    }

    private var modePicker: some View {
        VStack(spacing: 16) {
            Image(systemName: "circle.hexagongrid.fill")
                .font(.system(size: 56))
                .foregroundStyle(.tint)
                .accessibilityHidden(true)
            if let save = game.pendingSave {
                Button {
                    game.resumeSave()
                } label: {
                    VStack {
                        Text("Resume").font(.headline)
                        Text(resumeSummary(save)).font(.caption)
                    }
                    .frame(maxWidth: 240)
                }
                .buttonStyle(.borderedProminent)
                .tint(.green)
                .controlSize(.large)
                Text("or start a new game").font(.subheadline).foregroundStyle(.secondary)
            } else {
                Text("Choose a mode").font(.title2.bold())
            }
            ForEach(MatchThreeMode.all) { mode in
                Button {
                    requestNewGame(mode)
                } label: {
                    VStack {
                        Text(mode.title).font(.headline)
                        Text(mode.detail).font(.caption)
                    }
                    .frame(maxWidth: 240)
                }
                .buttonStyle(.borderedProminent)
                .tint(mode == .unlimited ? .purple : nil)
                .controlSize(.large)
            }
        }
        .padding()
    }

    private func playing(_ engine: MatchThreeEngine) -> some View {
        VStack(spacing: 16) {
            HStack {
                VStack(alignment: .leading) {
                    Text("Score").font(.caption).foregroundStyle(.secondary)
                    Text("\(game.displayedScore)")
                        .font(.title.bold().monospacedDigit())
                        .contentTransition(.numericText())
                }
                Spacer()
                if engine.isUnlimited {
                    Text("Unlimited")
                        .font(.caption.bold())
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(.purple.opacity(0.15), in: Capsule())
                        .foregroundStyle(.purple)
                    Spacer()
                }
                VStack(alignment: .trailing) {
                    Text(engine.isUnlimited ? "Moves Played" : "Moves Left").font(.caption).foregroundStyle(.secondary)
                    Text("\(engine.isUnlimited ? engine.movesPlayed : engine.movesLeft)")
                        .font(.title.bold().monospacedDigit())
                        .contentTransition(.numericText())
                }
            }
            .accessibilityElement(children: .combine)

            if !engine.isUnlimited {
                ProgressView(value: min(Double(game.displayedScore) / Double(engine.difficulty.targetScore), 1)) {
                    Text("Target \(engine.difficulty.targetScore.formatted())").font(.caption)
                }
            }

            MatchThreeBoardView(game: game)
                // Above the board, so it never hides a blast going off.
                .overlay(alignment: .top) {
                    if let callout = game.cascadeCallout {
                        CascadeCalloutView(multiplier: callout.multiplier)
                            .id(callout.id)
                            .transition(.scale(scale: 0.4).combined(with: .opacity))
                            .alignmentGuide(.top) { $0[.bottom] - 8 }
                            .allowsHitTesting(false)
                    }
                }

            Spacer(minLength: 0)
        }
        .padding()
        // Separate view from the New Game dialog: two dialogs on one view
        // means only one of them can present.
        .confirmationDialog("End this game?", isPresented: $confirmEnd, titleVisibility: .visible) {
            Button("End Game", role: .destructive) { game.endUnlimitedGame() }
        } message: {
            Text("You'll see your final score. The game can't be resumed afterwards.")
        }
        .overlay {
            if game.isOver && !game.isAnimating {
                if game.runEnded { summaryCard(engine) } else { endCard(engine) }
            }
        }
    }

    private func endCard(_ engine: MatchThreeEngine) -> some View {
        card {
            Text(engine.didWin ? "You Win!" : "Out of Moves").font(.largeTitle.bold())
            Text("\(engine.difficulty.title) · \(engine.score.formatted()) / \(engine.difficulty.targetScore.formatted())")
                .foregroundStyle(.secondary)
            if engine.didWin {
                Button("Keep Playing") { game.keepPlaying() }
                    .buttonStyle(.borderedProminent)
                    .tint(.purple)
                Text("Same board, no move limit").font(.caption).foregroundStyle(.secondary)
            }
            Button("Play Again") { game.newGame(.standard(engine.difficulty)) }
                .buttonStyle(.bordered)
        }
    }

    /// Shown when the player ends an unlimited game.
    private func summaryCard(_ engine: MatchThreeEngine) -> some View {
        card {
            Text("Game Over").font(.largeTitle.bold())
            Text("\(engine.score.formatted()) points").font(.title2.bold().monospacedDigit())
            Text("\(movesText(engine.movesPlayed)) played").foregroundStyle(.secondary)
            Button("Play Again") { game.newGame(.unlimited) }
                .buttonStyle(.borderedProminent)
                .tint(.purple)
            Button("Change Mode") { game.returnToStart() }
        }
    }

    private func card(@ViewBuilder _ content: () -> some View) -> some View {
        VStack(spacing: 12, content: content)
            .padding(32)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 24))
            .shadow(radius: 20)
    }
}

struct MatchThreeBoardView: View {
    let game: MatchThreeGame

    private static let size = MatchThreeEngine.size

    var body: some View {
        GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height)
            let cs = side / CGFloat(Self.size)
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 12).fill(.quaternary)
                ForEach(placedGems, id: \.gem.id) { item in
                    GemView(gem: item.gem, isSelected: game.selected == item.index)
                        .frame(width: cs, height: cs)
                        .contentShape(Rectangle())
                        .offset(x: CGFloat(item.index % Self.size) * cs, y: CGFloat(item.index / Self.size) * cs)
                        .transition(.asymmetric(
                            insertion: .offset(y: -cs * 2).combined(with: .opacity),
                            // Shrinks about its own cell; the offset doesn't move the default anchor.
                            removal: .scale(scale: 0.1, anchor: UnitPoint(x: CGFloat(item.index % Self.size) + 0.5, y: CGFloat(item.index / Self.size) + 0.5))
                                .combined(with: .opacity)
                        ))
                        // Without this, a cleared gem goes behind the board and is hidden.
                        .zIndex(1)
                        .onTapGesture { game.tap(item.index) }
                        .gesture(swipe(from: item.index, cellSize: cs))
                        .accessibilityElement()
                        .accessibilityLabel("\(GemView.name(of: item.gem)), row \(item.index / Self.size + 1), column \(item.index % Self.size + 1)")
                        .accessibilityAddTraits(game.selected == item.index ? [.isButton, .isSelected] : .isButton)
                }
                ForEach(game.blasts.sorted { $0.key < $1.key }, id: \.key) { index, special in
                    BlastView(special: special, index: index, cellSize: cs)
                        .transition(.opacity)
                        .zIndex(2)
                }
            }
            .frame(width: side, height: side)
            .clipShape(RoundedRectangle(cornerRadius: 12))
        }
        .aspectRatio(1, contentMode: .fit)
    }

    private var placedGems: [(index: Int, gem: MatchThreeEngine.Gem)] {
        game.cells.enumerated().compactMap { i, g in g.map { (i, $0) } }
    }

    private func swipe(from index: Int, cellSize: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: cellSize * 0.3)
            .onEnded { value in
                let dx = value.translation.width, dy = value.translation.height
                let r = index / Self.size, c = index % Self.size
                let target: Int?
                if abs(dx) > abs(dy) {
                    target = dx > 0 ? (c < Self.size - 1 ? index + 1 : nil) : (c > 0 ? index - 1 : nil)
                } else {
                    target = dy > 0 ? (r < Self.size - 1 ? index + Self.size : nil) : (r > 0 ? index - Self.size : nil)
                }
                if let target { Task { await game.swap(index, target) } }
            }
    }
}

/// Each kind has its own shape and color, so it is readable without color.
/// Powerups add a marker on top (or, for the color clearer, their own look).
struct GemView: View {
    let gem: MatchThreeEngine.Gem
    let isSelected: Bool

    static let symbols = ["circle.fill", "diamond.fill", "triangle.fill", "square.fill", "hexagon.fill", "star.fill"]
    static let colors: [Color] = [.red, .blue, .green, .yellow, .purple, .orange]
    static let names = ["Red circle", "Blue diamond", "Green triangle", "Yellow square", "Purple hexagon", "Orange star"]

    static func name(of gem: MatchThreeEngine.Gem) -> String {
        switch gem.special {
        case nil: names[gem.kind]
        case .rowClearer: "\(names[gem.kind]), row clearer"
        case .columnClearer: "\(names[gem.kind]), column clearer"
        case .bomb: "\(names[gem.kind]), bomb"
        case .colorClearer: "Color clearer"
        }
    }

    var body: some View {
        gemBody
            .shadow(color: .black.opacity(0.2), radius: 1, y: 1)
            .padding(6)
            .scaleEffect(isSelected ? 1.15 : 1)
            .background {
                if isSelected {
                    RoundedRectangle(cornerRadius: 8).fill(.white.opacity(0.35))
                }
            }
            .animation(.spring(duration: 0.2), value: isSelected)
            .animation(.spring(duration: 0.35, bounce: 0.5), value: gem.special)
    }

    @ViewBuilder
    private var gemBody: some View {
        if gem.special == .colorClearer {
            Image(systemName: "sparkles")
                .resizable()
                .scaledToFit()
                .foregroundStyle(AngularGradient(colors: Self.colors + [Self.colors[0]], center: .center))
                .padding(2)
                .background(Circle().fill(.white.opacity(0.85)))
                .overlay(Circle().strokeBorder(AngularGradient(colors: Self.colors + [Self.colors[0]], center: .center), lineWidth: 2.5))
        } else {
            Image(systemName: Self.symbols[gem.kind])
                .resizable()
                .scaledToFit()
                .foregroundStyle(Self.colors[gem.kind].gradient)
                .overlay { marker }
                .background {
                    if gem.special == .bomb {
                        Circle()
                            .strokeBorder(.white, lineWidth: 2.5)
                            .shadow(color: Self.colors[gem.kind], radius: 4)
                            .shadow(color: .white, radius: 2)
                            .padding(-5)
                    }
                }
        }
    }

    @ViewBuilder
    private var marker: some View {
        switch gem.special {
        case .rowClearer: markerSymbol("arrow.left.and.right")
        case .columnClearer: markerSymbol("arrow.up.and.down")
        case .bomb: markerSymbol("burst.fill")
        default: EmptyView()
        }
    }

    private func markerSymbol(_ name: String) -> some View {
        Image(systemName: name)
            .font(.system(size: 14, weight: .black))
            .foregroundStyle(.white)
            .shadow(color: .black.opacity(0.6), radius: 1)
    }
}

/// The flash of a powerup going off: a beam along its row or column, a
/// burst over a bomb's 3x3, or a ring for a color clearer.
struct BlastView: View {
    let special: MatchThreeEngine.Special
    let index: Int
    let cellSize: CGFloat

    @State private var grown = false
    private static let size = MatchThreeEngine.size

    var body: some View {
        let r = CGFloat(index / Self.size), c = CGFloat(index % Self.size)
        let board = cellSize * CGFloat(Self.size)
        Group {
            switch special {
            case .rowClearer:
                beam.frame(width: board, height: cellSize * 0.7)
                    .scaleEffect(x: grown ? 1 : 0.1, y: 1)
                    .offset(x: 0, y: r * cellSize + cellSize * 0.15)
            case .columnClearer:
                beam.frame(width: cellSize * 0.7, height: board)
                    .scaleEffect(x: 1, y: grown ? 1 : 0.1)
                    .offset(x: c * cellSize + cellSize * 0.15, y: 0)
            case .bomb:
                RoundedRectangle(cornerRadius: cellSize * 0.4)
                    .fill(RadialGradient(colors: [.white, .yellow, .orange.opacity(0)], center: .center,
                                         startRadius: 0, endRadius: cellSize * 1.6))
                    .frame(width: cellSize * 3, height: cellSize * 3)
                    .scaleEffect(grown ? 1 : 0.3)
                    .offset(x: (c - 1) * cellSize, y: (r - 1) * cellSize)
            case .colorClearer:
                Circle()
                    .strokeBorder(AngularGradient(colors: GemView.colors + [GemView.colors[0]], center: .center), lineWidth: 6)
                    .frame(width: cellSize * 3, height: cellSize * 3)
                    .scaleEffect(grown ? 1.2 : 0.3)
                    .offset(x: (c - 1) * cellSize, y: (r - 1) * cellSize)
            }
        }
        .opacity(grown ? 0.9 : 0.4)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onAppear { withAnimation(.easeOut(duration: 0.18)) { grown = true } }
    }

    private var beam: some View {
        Capsule().fill(LinearGradient(colors: [.white.opacity(0.2), .white, .yellow, .white, .white.opacity(0.2)],
                                      startPoint: .leading, endPoint: .trailing))
            .shadow(color: .yellow, radius: 8)
    }
}

/// Floating "Cascade ×N!" label over the board.
struct CascadeCalloutView: View {
    let multiplier: Int

    var body: some View {
        Text("Cascade ×\(multiplier)!")
            .font(.system(size: 30 + CGFloat(min(multiplier, 6)) * 3, weight: .heavy, design: .rounded))
            .foregroundStyle(.white)
            .padding(.horizontal, 18)
            .padding(.vertical, 8)
            .background(Capsule().fill(.orange.gradient))
            .shadow(radius: 8)
            .accessibilityHidden(true)
    }
}

#Preview {
    NavigationStack { MatchThreeView() }
}

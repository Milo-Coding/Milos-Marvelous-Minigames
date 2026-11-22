import SwiftUI

struct MatchThreeView: View {
    @State private var game = MatchThreeGame()
    @State private var confirmDifficulty: MatchThreeDifficulty?
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        Group {
            if let engine = game.engine {
                playing(engine)
            } else {
                difficultyPicker
            }
        }
        .navigationTitle("Match Three")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if game.engine != nil {
                Menu("New Game") {
                    ForEach(MatchThreeDifficulty.allCases) { d in
                        Button(d.title) { requestNewGame(d) }
                    }
                }
            }
        }
        .sensoryFeedback(.impact(weight: .light), trigger: game.displayedScore)
        .sensoryFeedback(.error, trigger: game.rejectedSwap) { _, new in new != nil }
        .confirmationDialog(
            "Abandon current game?",
            isPresented: Binding(get: { confirmDifficulty != nil }, set: { if !$0 { confirmDifficulty = nil } }),
            titleVisibility: .visible,
            presenting: confirmDifficulty
        ) { d in
            Button("Start New \(d.title) Game", role: .destructive) { game.newGame(d) }
        } message: { _ in
            Text("Your current score and moves will be lost.")
        }
        .onAppear { game.loadSave() }
        .onDisappear { game.persist() }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { game.persist() }
        }
    }

    private func requestNewGame(_ d: MatchThreeDifficulty) {
        if game.newGameNeedsConfirmation {
            confirmDifficulty = d
        } else {
            game.newGame(d)
        }
    }

    private var difficultyPicker: some View {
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
                        Text("\(save.difficulty.title) · \(save.score) pts · \(save.movesLeft) moves left").font(.caption)
                    }
                    .frame(maxWidth: 240)
                }
                .buttonStyle(.borderedProminent)
                .tint(.green)
                .controlSize(.large)
                Text("or start a new game").font(.subheadline).foregroundStyle(.secondary)
            } else {
                Text("Choose a difficulty").font(.title2.bold())
            }
            ForEach(MatchThreeDifficulty.allCases) { d in
                Button {
                    requestNewGame(d)
                } label: {
                    VStack {
                        Text(d.title).font(.headline)
                        Text("\(d.targetScore) points in \(d.moves) moves").font(.caption)
                    }
                    .frame(maxWidth: 240)
                }
                .buttonStyle(.borderedProminent)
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
                VStack(alignment: .trailing) {
                    Text("Moves").font(.caption).foregroundStyle(.secondary)
                    Text("\(engine.movesLeft)").font(.title.bold().monospacedDigit())
                }
            }
            .accessibilityElement(children: .combine)

            ProgressView(value: min(Double(game.displayedScore) / Double(engine.difficulty.targetScore), 1)) {
                Text("Target \(engine.difficulty.targetScore)").font(.caption)
            }

            MatchThreeBoardView(game: game)

            Spacer(minLength: 0)
        }
        .padding()
        .overlay {
            if engine.isFinished && !game.isAnimating { endCard(engine) }
        }
    }

    private func endCard(_ engine: MatchThreeEngine) -> some View {
        VStack(spacing: 12) {
            Text(engine.didWin ? "You Win!" : "Out of Moves").font(.largeTitle.bold())
            Text("\(engine.difficulty.title) · \(engine.score) / \(engine.difficulty.targetScore)")
                .foregroundStyle(.secondary)
            Button("Play Again") { game.newGame(engine.difficulty) }
                .buttonStyle(.borderedProminent)
        }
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
                    GemView(kind: item.gem.kind, isSelected: game.selected == item.index)
                        .frame(width: cs, height: cs)
                        .contentShape(Rectangle())
                        .offset(x: CGFloat(item.index % Self.size) * cs, y: CGFloat(item.index / Self.size) * cs)
                        .transition(.asymmetric(
                            insertion: .offset(y: -cs * 2).combined(with: .opacity),
                            removal: .scale(scale: 0.1).combined(with: .opacity)
                        ))
                        .onTapGesture { game.tap(item.index) }
                        .gesture(swipe(from: item.index, cellSize: cs))
                        .accessibilityElement()
                        .accessibilityLabel("\(GemView.names[item.gem.kind]), row \(item.index / Self.size + 1), column \(item.index % Self.size + 1)")
                        .accessibilityAddTraits(game.selected == item.index ? [.isButton, .isSelected] : .isButton)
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
struct GemView: View {
    let kind: Int
    let isSelected: Bool

    static let symbols = ["circle.fill", "diamond.fill", "triangle.fill", "square.fill", "hexagon.fill", "star.fill"]
    static let colors: [Color] = [.red, .blue, .green, .yellow, .purple, .orange]
    static let names = ["Red circle", "Blue diamond", "Green triangle", "Yellow square", "Purple hexagon", "Orange star"]

    var body: some View {
        Image(systemName: Self.symbols[kind])
            .resizable()
            .scaledToFit()
            .foregroundStyle(Self.colors[kind].gradient)
            .shadow(color: .black.opacity(0.2), radius: 1, y: 1)
            .padding(6)
            .scaleEffect(isSelected ? 1.15 : 1)
            .background {
                if isSelected {
                    RoundedRectangle(cornerRadius: 8).fill(.white.opacity(0.35))
                }
            }
            .animation(.spring(duration: 0.2), value: isSelected)
    }
}

#Preview {
    NavigationStack { MatchThreeView() }
}

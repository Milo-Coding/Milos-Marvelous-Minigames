import SwiftUI

struct GrillSortView: View {
    @State private var game = GrillSortGame()
    @State private var confirmAbandon = false
    @Environment(\.scenePhase) private var scenePhase

    /// One food per kind.
    static let foods = ["🌭", "🍢", "🥩", "🍤", "🌽", "🍄", "🧅", "🥕", "🫑", "🍗", "🧀", "🍕"]
    static let foodNames = ["Hot dog", "Skewer", "Steak", "Shrimp", "Corn", "Mushroom",
                            "Onion", "Carrot", "Pepper", "Drumstick", "Cheese", "Pizza"]

    var body: some View {
        Group {
            if let engine = game.engine {
                playing(engine)
            } else if game.isDealing {
                ProgressView("Firing up the grills…")
            } else {
                PuzzleSetupView(
                    gameID: GrillSortGame.gameID,
                    rules: "Tap a food, then tap another grill to move it there. Three of the same food on one grill are cooked and cleared, and an empty grill is refilled from the plates beneath it. Locked grills open once the food on their tag is cleared. Clear it all before time runs out.",
                    savedSummary: game.pendingSave.map { "\($0.difficulty.title) · \($0.cleared)/\($0.totalTriples) cleared · \(clockText($0.timeLeft)) left" },
                    startNeedsConfirmation: game.newGameNeedsConfirmation,
                    onResume: game.resumeSave,
                    onStart: { game.abandon(); game.newGame($0) }
                )
            }
        }
        .navigationTitle("Grill Sort")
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
        .onAppear {
            game.loadSave()
            game.isClockRunning = scenePhase == .active
        }
        .onDisappear {
            game.isClockRunning = false
            game.persist()
        }
        .onChange(of: scenePhase) { _, phase in
            game.isClockRunning = phase == .active
            if phase != .active { game.persist() }
        }
    }

    private func playing(_ engine: GrillSortEngine) -> some View {
        VStack(spacing: 14) {
            HStack {
                VStack(alignment: .leading) {
                    Text("Time").font(.caption).foregroundStyle(.secondary)
                    Text(clockText(engine.timeLeft))
                        .font(.title.bold().monospacedDigit())
                        .foregroundStyle(engine.timeLeft < 30 ? .red : .primary)
                        .contentTransition(.numericText(countsDown: true))
                }
                Spacer()
                VStack(alignment: .trailing) {
                    Text("Cleared").font(.caption).foregroundStyle(.secondary)
                    Text("\(engine.cleared)/\(engine.totalTriples)")
                        .font(.title.bold().monospacedDigit())
                        .contentTransition(.numericText())
                }
            }
            .accessibilityElement(children: .combine)

            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 12) {
                    ForEach(engine.grills.indices, id: \.self) { g in
                        GrillView(game: game, engine: engine, index: g)
                    }
                }
                .padding(.vertical, 4)
            }
            .scrollBounceBehavior(.basedOnSize)

            HStack(spacing: 24) {
                boosterButton("Undo", icon: "arrow.uturn.backward", count: engine.undosLeft, enabled: engine.canUndo, action: game.undo)
                boosterButton("Shuffle", icon: "shuffle", count: engine.shufflesLeft, enabled: engine.canShuffle, action: game.shuffle)
            }
        }
        .padding()
        .sensoryFeedback(.success, trigger: engine.cleared)
        .sensoryFeedback(.selection, trigger: game.selected)
        .overlay {
            if engine.isFinished { endCard(engine) }
        }
    }

    private func boosterButton(_ title: String, icon: String, count: Int, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button {
            withAnimation(.spring(duration: 0.35)) { action() }
        } label: {
            Label("\(title) (\(count))", systemImage: icon)
                .font(.headline)
                .padding(.horizontal, 6)
        }
        .buttonStyle(.bordered)
        .tint(.orange)
        .disabled(!enabled)
    }

    private func endCard(_ engine: GrillSortEngine) -> some View {
        VStack(spacing: 12) {
            Text(engine.isWon ? "All Cooked!" : engine.isOutOfTime ? "Time's Up" : "Out of Moves")
                .font(.largeTitle.bold())
            Text("\(engine.difficulty.title) · \(engine.cleared)/\(engine.totalTriples) cleared")
                .foregroundStyle(.secondary)
            if engine.isWon {
                Text("\(clockText(engine.timeLeft)) to spare").font(.headline)
            }
            Button("Play Again") { game.newGame(engine.difficulty) }
                .buttonStyle(.borderedProminent)
                .tint(.orange)
            Button("Change Difficulty") { game.abandon() }
        }
        .padding(32)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 24))
        .shadow(radius: 20)
    }
}

/// One Grill: three Spots on a grate, and the Plate Stack waiting beneath.
struct GrillView: View {
    let game: GrillSortGame
    let engine: GrillSortEngine
    let index: Int

    private var grill: GrillSortEngine.Grill { engine.grills[index] }

    var body: some View {
        let canDrop = game.selected.map { engine.canMove(from: $0, toGrill: index) } ?? false
        VStack(spacing: 4) {
            ZStack {
                RoundedRectangle(cornerRadius: 12)
                    .fill(LinearGradient(colors: [Color(white: 0.28), Color(white: 0.16)], startPoint: .top, endPoint: .bottom))
                grate
                if let key = grill.lockKey {
                    lid(key: key)
                } else {
                    HStack(spacing: 0) {
                        ForEach(0..<GrillSortEngine.spotsPerGrill, id: \.self) { i in spot(i) }
                    }
                    .padding(.horizontal, 4)
                }
            }
            .frame(height: 64)
            .overlay {
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(canDrop ? Color.orange : .clear, lineWidth: 3)
            }
            .overlay {
                if engine.lastClear == index {
                    Image(systemName: "sparkles").font(.title).foregroundStyle(.yellow)
                        .transition(.scale.combined(with: .opacity))
                        .allowsHitTesting(false)
                }
            }
            .contentShape(Rectangle())
            .onTapGesture { withAnimation(.spring(duration: 0.3)) { game.tapGrill(index) } }
            plates
        }
        .animation(.spring(duration: 0.3), value: grill)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Grill \(index + 1)")
    }

    private var grate: some View {
        Canvas { ctx, size in
            var p = Path()
            for i in 1..<6 {
                let x = size.width * CGFloat(i) / 6
                p.move(to: CGPoint(x: x, y: 6))
                p.addLine(to: CGPoint(x: x, y: size.height - 6))
            }
            p.move(to: CGPoint(x: 6, y: size.height / 2))
            p.addLine(to: CGPoint(x: size.width - 6, y: size.height / 2))
            ctx.stroke(p, with: .color(.red.opacity(0.25)), lineWidth: 2)
        }
        .allowsHitTesting(false)
    }

    private func spot(_ i: Int) -> some View {
        let s = GrillSortEngine.Spot(grill: index, index: i)
        let kind = grill.spots[i]
        let isSelected = game.selected == s
        return ZStack {
            if let kind {
                Text(GrillSortView.foods[kind])
                    .font(.system(size: 34))
                    .scaleEffect(isSelected ? 1.25 : 1)
                    .offset(y: isSelected ? -8 : 0)
                    .shadow(color: isSelected ? .orange : .clear, radius: 6)
                    .transition(.scale.combined(with: .opacity))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        .onTapGesture { withAnimation(.spring(duration: 0.3)) { game.tap(s) } }
        .accessibilityElement()
        .accessibilityLabel(kind.map { GrillSortView.foodNames[$0] } ?? "Empty spot")
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }

    private func lid(key: Int) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "lock.fill").foregroundStyle(.white.opacity(0.8))
            Text(GrillSortView.foods[key])
                .font(.system(size: 26))
                .padding(4)
                .background(RoundedRectangle(cornerRadius: 6).fill(Color(white: 0.95)))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color(white: 0.42)))
        .accessibilityElement()
        .accessibilityLabel("Locked until \(GrillSortView.foodNames[key]) is cleared")
    }

    /// The next plate's food, small, with a count of plates still below.
    private var plates: some View {
        HStack(spacing: 2) {
            if let next = grill.plates.first {
                ForEach(next.indices, id: \.self) { i in
                    Text(GrillSortView.foods[next[i]]).font(.system(size: 14))
                }
                if grill.plates.count > 1 {
                    Text("+\(grill.plates.count - 1)").font(.caption2.bold()).foregroundStyle(.secondary)
                }
            } else {
                Text(" ").font(.system(size: 14))
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 2)
        .background(Capsule().fill(grill.plates.isEmpty ? Color.clear : Color(.secondarySystemBackground)))
        .accessibilityLabel(grill.plates.isEmpty ? "No plates left" : "\(grill.plates.count) plates waiting")
    }
}

#Preview {
    NavigationStack { GrillSortView() }
}

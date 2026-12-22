import SwiftUI

struct GrillSortView: View {
    @State private var game = GrillSortGame()
    @State private var confirmAbandon = false
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dismiss) private var dismiss

    /// The coordinate space drags and Grill frames are measured in.
    static let board = "grillSortBoard"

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
                    rules: "Tap a food, then tap another grill to move it there, or drag it across. Three of the same food on one grill are cooked and cleared, and an empty grill is refilled from the plates beneath it. Locked grills open once the food on their tag is cleared. Clear it all before time runs out.",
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
            if let engine = game.engine {
                if !engine.isFinished && !game.isPaused {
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
            .scrollDisabled(game.drag != nil)

            HStack(spacing: 24) {
                boosterButton("Undo", icon: "arrow.uturn.backward", count: engine.undosLeft, enabled: engine.canUndo, action: game.undo)
                boosterButton("Shuffle", icon: "shuffle", count: engine.shufflesLeft, enabled: engine.canShuffle, action: game.shuffle)
            }
        }
        .coordinateSpace(.named(Self.board))
        .overlay { draggedFood(engine) }
        .padding()
        .sensoryFeedback(.success, trigger: engine.cleared)
        .sensoryFeedback(.selection, trigger: game.selected)
        .sensoryFeedback(.selection, trigger: game.drag?.spot)
        .overlay {
            if game.isPaused && !engine.isFinished {
                pauseCard(engine)
            } else if engine.isFinished {
                endCard(engine)
            }
        }
    }

    /// The food under the finger while dragging.
    @ViewBuilder
    private func draggedFood(_ engine: GrillSortEngine) -> some View {
        if let d = game.drag, let kind = engine.item(at: d.spot) {
            Text(Self.foods[kind])
                .font(.system(size: 44))
                .shadow(color: .orange, radius: 8)
                .position(x: d.location.x, y: d.location.y - 24)
                .allowsHitTesting(false)
        }
    }

    /// Covers the board so a paused game can't be studied.
    private func pauseCard(_ engine: GrillSortEngine) -> some View {
        ZStack {
            Rectangle().fill(.background).ignoresSafeArea()
            VStack(spacing: 14) {
                Image(systemName: "pause.circle.fill").font(.system(size: 56)).foregroundStyle(.orange)
                Text("Paused").font(.largeTitle.bold())
                Text("\(engine.difficulty.title) · \(clockText(engine.timeLeft)) left · \(engine.cleared)/\(engine.totalTriples) cleared")
                    .foregroundStyle(.secondary)
                Button("Resume") { withAnimation { game.resume() } }
                    .buttonStyle(.borderedProminent)
                    .tint(.orange)
                    .font(.headline)
                if engine.canRestart {
                    Button("Restart") { withAnimation { game.restart() } }
                        .buttonStyle(.bordered)
                        .tint(.orange)
                }
                Button("Quit to Library") {
                    game.persist()
                    dismiss()
                }
            }
            .padding(32)
        }
        .transition(.opacity)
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
        let canDrop = (game.drag?.spot ?? game.selected).map { engine.canMove(from: $0, toGrill: index) } ?? false
        VStack(spacing: 4) {
            ZStack {
                RoundedRectangle(cornerRadius: 12)
                    .fill(LinearGradient(colors: [Color(white: 0.28), Color(white: 0.16)], startPoint: .top, endPoint: .bottom))
                grate
                if let key = grill.lockKey {
                    lid(key: key).zIndex(1)
                } else {
                    HStack(spacing: 0) {
                        ForEach(0..<GrillSortEngine.spotsPerGrill, id: \.self) { i in spot(i) }
                    }
                    .padding(.horizontal, 4)
                }
            }
            .frame(height: 64)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(GrillSortView.board)) } action: { game.grillFrames[index] = $0 }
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
        .opacity(game.drag?.spot == s ? 0 : 1)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        .onTapGesture { withAnimation(.spring(duration: 0.3)) { game.tap(s) } }
        .gesture(dragGesture(s))
        .accessibilityElement()
        .accessibilityLabel(kind.map { GrillSortView.foodNames[$0] } ?? "Empty spot")
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }

    private func dragGesture(_ s: GrillSortEngine.Spot) -> some Gesture {
        DragGesture(minimumDistance: 6, coordinateSpace: .named(GrillSortView.board))
            .onChanged { v in game.dragChanged(s, start: v.startLocation, location: v.location) }
            .onEnded { v in
                guard let d = game.drag, d.spot == s else { return }
                if withAnimation(.spring(duration: 0.3), { game.dragEnded(at: v.location) }) { return }
                // Not allowed here: spring back, then let go.
                withAnimation(.spring(duration: 0.25)) { game.drag?.location = d.start }
                Task {
                    try? await Task.sleep(for: .milliseconds(250))
                    if game.drag?.spot == s { game.drag = nil }
                }
            }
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

import SwiftUI

struct PaintSortView: View {
    @State private var game = PaintSortGame()
    @State private var isPaused = false
    @State private var confirmAbandon = false
    @Environment(\.scenePhase) private var scenePhase

    /// The coordinate space vial frames are measured in.
    static let board = "paintSortBoard"

    /// One paint per color index.
    static let paints: [Color] = [
        Color(red: 0.90, green: 0.18, blue: 0.20), Color(red: 1.00, green: 0.55, blue: 0.10),
        Color(red: 0.98, green: 0.84, blue: 0.15), Color(red: 0.55, green: 0.85, blue: 0.20),
        Color(red: 0.08, green: 0.50, blue: 0.25), Color(red: 0.25, green: 0.82, blue: 0.90),
        Color(red: 0.15, green: 0.42, blue: 0.95), Color(red: 0.20, green: 0.15, blue: 0.55),
        Color(red: 0.62, green: 0.30, blue: 0.85), Color(red: 0.98, green: 0.50, blue: 0.75),
        Color(red: 0.50, green: 0.30, blue: 0.15), Color(red: 0.55, green: 0.55, blue: 0.58),
    ]

    static let rules = "Tap a vial, then tap another to pour into it. Paint only pours onto the same color or into an empty vial, and a vial holds 4 layers. Sort every color into its own vial."

    var body: some View {
        Group {
            if let engine = game.engine {
                playing(engine)
            } else if game.isDealing {
                ProgressView("Mixing the paint…")
            } else {
                PuzzleSetupView(
                    gameID: PaintSortGame.gameID,
                    rules: Self.rules,
                    savedSummary: game.pendingSave.map { "\($0.difficulty.title) · \($0.sortedVials)/\($0.colorCount) sorted" },
                    startNeedsConfirmation: game.newGameNeedsConfirmation,
                    onResume: game.resumeSave,
                    onStart: { game.abandon(); game.newGame($0) }
                )
            }
        }
        .navigationTitle("Paint Sort")
        .navigationBarTitleDisplayMode(.inline)
        .pauseMenu(isPaused: $isPaused, canPause: game.engine.map { !$0.isFinished } ?? false, tint: .pink,
                   summary: game.engine.map { "\($0.sortedVials) of \($0.colorCount) sorted" } ?? "", rules: Self.rules, onRestart: game.restart)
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

    private func playing(_ engine: PaintSortEngine) -> some View {
        VStack(spacing: 16) {
            HStack {
                VStack(alignment: .leading) {
                    Text("Sorted").font(.caption).foregroundStyle(.secondary)
                    Text("\(engine.sortedVials)/\(engine.colorCount)")
                        .font(.title.bold().monospacedDigit())
                        .contentTransition(.numericText())
                }
                Spacer()
                Text(engine.difficulty.title).font(.headline).foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)

            Spacer(minLength: 0)
            vialRows(engine)
                .coordinateSpace(.named(Self.board))
                .overlay { pouringVial(engine) }
            Spacer(minLength: 0)

            if engine.isStuck && game.pour == nil {
                stuckBanner
            } else {
                HStack(spacing: 24) {
                    Button { withAnimation(.spring(duration: 0.3)) { game.undo() } } label: {
                        Label("Undo", systemImage: "arrow.uturn.backward").font(.headline)
                    }
                    .disabled(!engine.canUndo || game.pour != nil)
                    Button { withAnimation(.spring(duration: 0.3)) { game.restart() } } label: {
                        Label("Restart", systemImage: "arrow.counterclockwise").font(.headline)
                    }
                    .disabled(!engine.hasStarted)
                }
                .buttonStyle(.bordered)
                .tint(.purple)
            }
        }
        .padding()
        .sensoryFeedback(.selection, trigger: game.selected)
        .sensoryFeedback(.success, trigger: engine.sortedVials)
        .overlay {
            if engine.isWon && game.pour == nil { winCard(engine) }
        }
    }

    /// Vials in one row, or two when there are more than 7.
    private func vialRows(_ engine: PaintSortEngine) -> some View {
        let n = engine.vials.count
        let perRow = n <= 7 ? n : (n + 1) / 2
        let rows = stride(from: 0, to: n, by: perRow).map { Array($0..<min(n, $0 + perRow)) }
        return VStack(spacing: 28) {
            ForEach(rows, id: \.self) { row in
                HStack(spacing: 12) {
                    ForEach(row, id: \.self) { i in vial(i, engine: engine) }
                }
            }
        }
        .padding(.top, 20)
    }

    private func vial(_ i: Int, engine: PaintSortEngine) -> some View {
        let isSelected = game.selected == i && game.pour == nil
        return VialView(layers: engine.vials[i], highlighted: isSelected)
            .offset(y: isSelected ? -18 : 0)
            .opacity(game.pour?.from == i ? 0 : 1)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(Self.board)) } action: { game.vialFrames[i] = $0 }
            .contentShape(Rectangle())
            .onTapGesture { withAnimation(.spring(duration: 0.25)) { game.tap(i) } }
            .animation(.spring(duration: 0.25), value: isSelected)
            .accessibilityElement()
            .accessibilityLabel("Vial \(i + 1), \(engine.vials[i].isEmpty ? "empty" : "\(engine.vials[i].count) layers")")
            .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }

    /// The source vial while it flies over the target, tilts and pours.
    @ViewBuilder
    private func pouringVial(_ engine: PaintSortEngine) -> some View {
        if let p = game.pour, let from = game.vialFrames[p.from], let to = game.vialFrames[p.to] {
            let dir: CGFloat = to.midX >= from.midX ? 1 : -1
            let over = CGPoint(x: to.midX - dir * from.width * 0.75, y: to.minY - from.height * 0.32)
            let center: CGPoint = switch p.phase {
            case .lifted: CGPoint(x: from.midX, y: from.midY - 18)
            case .over, .flowing: over
            case .returning: CGPoint(x: from.midX, y: from.midY)
            }
            let angle: Double = switch p.phase {
            case .lifted, .returning: 0
            case .over: dir * 65
            case .flowing: dir * 82
            }
            ZStack {
                if p.phase == .flowing {
                    Capsule()
                        .fill(Self.paints[p.color])
                        .frame(width: 6, height: from.height * 0.45)
                        .position(x: to.midX, y: to.minY - from.height * 0.05)
                        .transition(.opacity)
                }
                VialView(layers: engine.vials[p.from], highlighted: false)
                    .frame(width: from.width, height: from.height)
                    .rotationEffect(.degrees(angle))
                    .position(center)
            }
            .allowsHitTesting(false)
        }
    }

    private var stuckBanner: some View {
        VStack(spacing: 8) {
            Text("No moves left").font(.headline)
            HStack(spacing: 16) {
                Button("Undo", systemImage: "arrow.uturn.backward") { withAnimation { game.undo() } }
                Button("Restart", systemImage: "arrow.counterclockwise") { withAnimation { game.restart() } }
            }
            .buttonStyle(.borderedProminent)
            .tint(.purple)
        }
        .padding()
        .frame(maxWidth: .infinity)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }

    private func winCard(_ engine: PaintSortEngine) -> some View {
        VStack(spacing: 12) {
            Text("All Sorted!").font(.largeTitle.bold())
            Text("\(engine.difficulty.title) · \(engine.colorCount) colors").foregroundStyle(.secondary)
            Button("Play Again") { game.newGame(engine.difficulty) }
                .buttonStyle(.borderedProminent)
                .tint(.purple)
            Button("Change Difficulty") { game.abandon() }
        }
        .padding(32)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 24))
        .shadow(radius: 20)
    }
}

/// A glass vial with its paint layers, bottom first.
struct VialView: View {
    let layers: [Int]
    let highlighted: Bool

    static let layerHeight: CGFloat = 34
    static let width: CGFloat = 44

    private var tube: UnevenRoundedRectangle {
        UnevenRoundedRectangle(topLeadingRadius: 4, bottomLeadingRadius: Self.width / 2,
                               bottomTrailingRadius: Self.width / 2, topTrailingRadius: 4)
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            tube.fill(Color.secondary.opacity(0.12))
            VStack(spacing: 0) {
                ForEach(Array(layers.enumerated().reversed()), id: \.offset) { _, color in
                    // Flat color so layers of one color read as one block.
                    Rectangle()
                        .fill(PaintSortView.paints[color % PaintSortView.paints.count])
                        .frame(height: Self.layerHeight)
                        .transition(.opacity)
                }
            }
            // One glassy sheen across the whole vial, not per layer.
            .overlay {
                LinearGradient(stops: [.init(color: .white.opacity(0.28), location: 0),
                                       .init(color: .white.opacity(0.05), location: 0.35),
                                       .init(color: .black.opacity(0.12), location: 1)],
                               startPoint: .leading, endPoint: .trailing)
            }
            .clipShape(tube)
            tube.strokeBorder(highlighted ? Color.purple : Color.secondary.opacity(0.6), lineWidth: highlighted ? 3 : 2)
        }
        .frame(width: Self.width, height: Self.layerHeight * CGFloat(PaintSortEngine.capacity) + 14)
    }
}

#Preview {
    NavigationStack { PaintSortView() }
}

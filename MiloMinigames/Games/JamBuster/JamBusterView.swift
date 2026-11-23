import SwiftUI

struct JamBusterView: View {
    @State private var game = JamBusterGame()
    @State private var confirmAbandon = false
    @Environment(\.scenePhase) private var scenePhase

    static let paints: [Color] = [.red, .blue, .green, .orange, .purple, .teal, .pink, .yellow]

    var body: some View {
        Group {
            if let engine = game.engine {
                playing(engine)
            } else {
                PuzzleSetupView(
                    gameID: JamBusterGame.gameID,
                    rules: "Every car points one way. Tap a car to drive it straight off the board. If something's in its way it bumps and you lose a heart. Clear every car before you lose all 3 hearts.",
                    savedSummary: game.pendingSave.map { "\($0.difficulty.title) · \($0.cleared)/\($0.total) out · \($0.hearts) hearts" },
                    startNeedsConfirmation: game.newGameNeedsConfirmation,
                    onResume: game.resumeSave,
                    onStart: { game.abandon(); game.newGame($0) }
                )
            }
        }
        .navigationTitle("Jam Buster")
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

    private func playing(_ engine: JamBusterEngine) -> some View {
        VStack(spacing: 16) {
            HStack {
                HStack(spacing: 4) {
                    ForEach(0..<JamBusterEngine.startingHearts, id: \.self) { i in
                        Image(systemName: i < engine.hearts ? "heart.fill" : "heart")
                            .foregroundStyle(.red)
                            .symbolEffect(.bounce, value: engine.hearts)
                    }
                }
                .font(.title2)
                .accessibilityElement()
                .accessibilityLabel("\(engine.hearts) hearts left")
                Spacer()
                Text("\(engine.cleared)/\(engine.total) out")
                    .font(.title2.bold().monospacedDigit())
                    .contentTransition(.numericText())
            }
            JamBusterBoard(game: game, engine: engine)
            Spacer(minLength: 0)
        }
        .padding()
        .sensoryFeedback(.error, trigger: game.lastBump)
        .sensoryFeedback(.impact(weight: .light), trigger: engine.cleared)
        .overlay {
            if engine.isFinished { endCard(engine) }
        }
    }

    private func endCard(_ engine: JamBusterEngine) -> some View {
        VStack(spacing: 12) {
            Text(engine.isWon ? "Jam Busted!" : "Out of Hearts").font(.largeTitle.bold())
            Text("\(engine.difficulty.title) · \(engine.cleared)/\(engine.total) out").foregroundStyle(.secondary)
            Button("Play Again") { game.newGame(engine.difficulty) }
                .buttonStyle(.borderedProminent)
            Button("Change Difficulty") { game.abandon() }
        }
        .padding(32)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 24))
        .shadow(radius: 20)
    }
}

struct JamBusterBoard: View {
    let game: JamBusterGame
    let engine: JamBusterEngine

    var body: some View {
        GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height)
            let s = side / CGFloat(engine.size)
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 12).fill(Color(white: 0.32))
                Path { p in
                    for i in 1..<engine.size {
                        p.move(to: CGPoint(x: CGFloat(i) * s, y: 0)); p.addLine(to: CGPoint(x: CGFloat(i) * s, y: side))
                        p.move(to: CGPoint(x: 0, y: CGFloat(i) * s)); p.addLine(to: CGPoint(x: side, y: CGFloat(i) * s))
                    }
                }
                .stroke(.white.opacity(0.12), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
                ForEach(engine.vehicles) { v in
                    VehicleView(vehicle: v, cell: s, shake: game.lastBump.map { $0.vehicle == v.id || $0.blocker == v.id ? $0.count : 0 } ?? 0)
                        .offset(x: CGFloat(min(v.col, v.front.col)) * s, y: CGFloat(min(v.row, v.front.row)) * s)
                        .onTapGesture { withAnimation(.easeIn(duration: 0.35)) { game.tap(v.id) } }
                        .transition(.asymmetric(insertion: .identity, removal: exit(v, side: side)))
                }
            }
            .frame(width: side, height: side)
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .aspectRatio(1, contentMode: .fit)
    }

    /// Drives off the board in the vehicle's direction.
    private func exit(_ v: JamBusterEngine.Vehicle, side: CGFloat) -> AnyTransition {
        let d = v.direction.step
        return .offset(x: CGFloat(d.dc) * side, y: CGFloat(d.dr) * side)
    }
}

/// A car or truck: a rounded body with a windshield at the front and an
/// arrow showing where it will drive.
struct VehicleView: View {
    let vehicle: JamBusterEngine.Vehicle
    let cell: CGFloat
    /// Changes when this vehicle is part of a Bump.
    let shake: Int

    private var horizontal: Bool { vehicle.direction == .left || vehicle.direction == .right }

    var body: some View {
        let long = CGFloat(vehicle.length) * cell, short = cell
        let color = JamBusterView.paints[vehicle.paint % JamBusterView.paints.count]
        RoundedRectangle(cornerRadius: cell * 0.25)
            .fill(color.gradient)
            .overlay {
                Image(systemName: arrow)
                    .font(.system(size: cell * 0.42, weight: .black))
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.3), radius: 1)
            }
            .overlay(alignment: windshieldEdge) {
                RoundedRectangle(cornerRadius: cell * 0.1)
                    .fill(.white.opacity(0.55))
                    .frame(width: horizontal ? cell * 0.18 : cell * 0.6, height: horizontal ? cell * 0.6 : cell * 0.18)
                    .padding(cell * 0.12)
            }
            .padding(cell * 0.08)
            .frame(width: horizontal ? long : short, height: horizontal ? short : long)
            .modifier(Shake(distance: cell * 0.12, horizontal: horizontal, animatableData: CGFloat(shake)))
            .animation(.linear(duration: 0.3), value: shake)
            .contentShape(Rectangle())
            .accessibilityElement()
            .accessibilityLabel("\(vehicle.length == 3 ? "Truck" : "Car") facing \(vehicle.direction.rawValue)")
            .accessibilityAddTraits(.isButton)
    }

    private var arrow: String {
        switch vehicle.direction {
        case .up: "arrow.up"
        case .down: "arrow.down"
        case .left: "arrow.left"
        case .right: "arrow.right"
        }
    }

    private var windshieldEdge: Alignment {
        switch vehicle.direction {
        case .up: .top
        case .down: .bottom
        case .left: .leading
        case .right: .trailing
        }
    }
}

/// Wobbles back and forth once each time `animatableData` goes up by 1.
struct Shake: GeometryEffect {
    var distance: CGFloat
    var horizontal: Bool
    var animatableData: CGFloat

    func effectValue(size: CGSize) -> ProjectionTransform {
        let x = distance * sin(animatableData * .pi * 4)
        return ProjectionTransform(CGAffineTransform(translationX: horizontal ? x : 0, y: horizontal ? 0 : x))
    }
}

#Preview {
    NavigationStack { JamBusterView() }
}

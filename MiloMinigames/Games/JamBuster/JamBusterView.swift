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
    /// How long a blocked Vehicle takes to reach what it hits.
    static let lungeTime = 0.13

    let game: JamBusterGame
    let engine: JamBusterEngine
    @State private var effects: [JamEffect] = []
    /// Vehicles on their way out: off the engine's board but still in view.
    @State private var leaving: [JamBusterEngine.Vehicle] = []

    var body: some View {
        GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height)
            let s = side / CGFloat(engine.size)
            ZStack(alignment: .topLeading) {
                JamLotArt(cells: engine.size)
                ForEach(leaving) { LeavingVehicle(vehicle: $0, cell: s, side: side) }
                ForEach(engine.vehicles) { v in
                    VehicleView(vehicle: v, cell: s, gap: gap(ahead: v), bump: game.lastBump)
                        .offset(x: CGFloat(min(v.col, v.front.col)) * s, y: CGFloat(min(v.row, v.front.row)) * s)
                        .onTapGesture { tap(v) }
                        .transition(.identity)
                }
                ForEach(effects) { JamEffectView(effect: $0, cell: s) }
            }
            .frame(width: side, height: side)
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .aspectRatio(1, contentMode: .fit)
    }

    private func tap(_ v: JamBusterEngine.Vehicle) {
        guard !engine.isFinished else { return }
        let d = v.direction.step
        if engine.blocker(of: v) != nil {
            show(.bump, at: v.front, cellsAhead: CGFloat(gap(ahead: v)) + 0.5, d)
        } else {
            show(.exhaust, at: (v.row, v.col), cellsAhead: -0.4, d)
            leaving.append(v)
            Task {
                try? await Task.sleep(for: .seconds(0.5))
                leaving.removeAll { $0 == v }
            }
        }
        withAnimation(.easeIn(duration: 0.35)) { game.tap(v.id) }
    }

    /// Shows an effect some way ahead of a cell's middle, then clears it away.
    private func show(_ kind: JamEffect.Kind, at c: (row: Int, col: Int), cellsAhead n: CGFloat, _ d: (dr: Int, dc: Int)) {
        let effect = JamEffect(kind: kind, x: CGFloat(c.col) + 0.5 + CGFloat(d.dc) * n, y: CGFloat(c.row) + 0.5 + CGFloat(d.dr) * n, step: d)
        effects.append(effect)
        Task {
            try? await Task.sleep(for: .seconds(0.8))
            effects.removeAll { $0.id == effect.id }
        }
    }

    /// Empty cells between a Vehicle and whatever blocks it.
    private func gap(ahead v: JamBusterEngine.Vehicle) -> Int {
        guard let b = engine.blocker(of: v) else { return 0 }
        return b.cells.map { abs($0.row - v.front.row) + abs($0.col - v.front.col) }.min()! - 1
    }
}

/// A Vehicle that's clear to go, driving off the board. It runs its own
/// animation because a removal transition gets dropped here.
struct LeavingVehicle: View {
    let vehicle: JamBusterEngine.Vehicle
    let cell: CGFloat
    let side: CGFloat
    @State private var gone = false

    var body: some View {
        let d = vehicle.direction.step
        VehicleView(vehicle: vehicle, cell: cell, gap: 0, bump: nil)
            .offset(x: CGFloat(min(vehicle.col, vehicle.front.col)) * cell + (gone ? CGFloat(d.dc) * side : 0),
                    y: CGFloat(min(vehicle.row, vehicle.front.row)) * cell + (gone ? CGFloat(d.dr) * side : 0))
            .animation(.easeIn(duration: 0.4), value: gone)
            .transition(.identity)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .onAppear { gone = true }
    }
}

/// A Vehicle on the board. In a Bump the tapped one drives into its blocker
/// and rolls back, and the blocker shakes.
struct VehicleView: View {
    let vehicle: JamBusterEngine.Vehicle
    let cell: CGFloat
    /// Empty cells ahead before it hits something.
    let gap: Int
    let bump: JamBusterGame.Bump?
    @State private var lunges = 0
    @State private var hits = 0

    private var horizontal: Bool { vehicle.direction == .left || vehicle.direction == .right }

    var body: some View {
        let long = CGFloat(vehicle.length) * cell, d = vehicle.direction.step
        let reach = (CGFloat(gap) + 0.1) * cell
        JamVehicleArt(vehicle, color: JamBusterView.paints[vehicle.paint % JamBusterView.paints.count])
            .padding(cell * 0.05)
            .frame(width: horizontal ? long : cell, height: horizontal ? cell : long)
            .modifier(Shake(distance: cell * 0.08, horizontal: horizontal, animatableData: CGFloat(hits)))
            .animation(.linear(duration: 0.3).delay(JamBusterBoard.lungeTime), value: hits)
            .keyframeAnimator(initialValue: 0.0, trigger: lunges) { view, t in
                view.offset(x: CGFloat(d.dc) * reach * t, y: CGFloat(d.dr) * reach * t)
            } keyframes: { _ in
                CubicKeyframe(1, duration: JamBusterBoard.lungeTime)
                CubicKeyframe(0, duration: 0.35)
            }
            .onChange(of: bump) { _, bump in
                if bump?.vehicle == vehicle.id { lunges += 1 } else if bump?.blocker == vehicle.id { hits += 1 }
            }
            .contentShape(Rectangle())
            .accessibilityElement()
            .accessibilityLabel("\(vehicle.length == 3 ? "Truck" : "Car") facing \(vehicle.direction.rawValue)")
            .accessibilityAddTraits(.isButton)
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

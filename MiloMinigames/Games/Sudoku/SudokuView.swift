import SwiftUI

struct SudokuView: View {
    @State private var game = SudokuGame()
    @State private var confirmDifficulty: SudokuDifficulty?
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        Group {
            if game.isGenerating {
                ProgressView("Generating puzzle…")
            } else if let engine = game.engine {
                playing(engine)
            } else {
                difficultyPicker
            }
        }
        .navigationTitle("Sudoku")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if game.canPause {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        game.isPaused ? game.resume() : game.pause()
                    } label: {
                        Label(game.isPaused ? "Resume" : "Pause",
                              systemImage: game.isPaused ? "play.fill" : "pause.fill")
                    }
                }
            }
            if game.engine != nil {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu("New Game") {
                        ForEach(SudokuDifficulty.allCases) { d in
                            Button(d.title) { requestNewGame(d) }
                        }
                    }
                }
            }
        }
        .confirmationDialog(
            "Abandon current game?",
            isPresented: Binding(get: { confirmDifficulty != nil }, set: { if !$0 { confirmDifficulty = nil } }),
            titleVisibility: .visible,
            presenting: confirmDifficulty
        ) { d in
            Button("Start New \(d.title) Game", role: .destructive) { Task { await game.newGame(d) } }
        } message: { _ in
            Text("Your progress on the current puzzle will be lost.")
        }
        .onAppear { game.loadSave() }
        .onDisappear { game.appDidLeave() }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { game.appDidLeave() }
        }
    }

    private func requestNewGame(_ d: SudokuDifficulty) {
        if game.newGameNeedsConfirmation {
            confirmDifficulty = d
        } else {
            Task { await game.newGame(d) }
        }
    }

    private var difficultyPicker: some View {
        VStack(spacing: 16) {
            Image(systemName: "square.grid.3x3")
                .font(.system(size: 56))
                .foregroundStyle(.tint)
                .accessibilityHidden(true)
            if let save = game.pendingSave {
                Button {
                    game.resumeSave()
                } label: {
                    VStack {
                        Text("Resume").font(.headline)
                        Text("\(save.engine.difficulty.title) · \(Self.format(Int(save.elapsed)))").font(.caption)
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
            ForEach(SudokuDifficulty.allCases) { d in
                Button {
                    requestNewGame(d)
                } label: {
                    Text(d.title).font(.headline).frame(maxWidth: 240)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
            }
        }
        .padding()
    }

    private func playing(_ engine: SudokuEngine) -> some View {
        VStack(spacing: 16) {
            HStack {
                Text(engine.difficulty.title)
                Spacer()
                elapsed
                Spacer()
                Text("Mistakes: \(engine.mistakes)")
            }
            .font(.subheadline.monospacedDigit())
            .foregroundStyle(.secondary)

            ZStack {
                VStack(spacing: 16) {
                    SudokuBoardView(engine: engine, selectedCell: game.selectedCell) { game.selectedCell = $0 }
                    controls(engine)
                }
                .opacity(game.isPaused ? 0 : 1)
                .allowsHitTesting(!game.isPaused)
                .accessibilityHidden(game.isPaused)

                if game.isPaused { pausedPanel }
            }
            Spacer(minLength: 0)
        }
        .padding()
        .overlay {
            if engine.isFinished { winCard(engine) }
        }
    }

    private var elapsed: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let seconds = Int(game.elapsed(at: context.date))
            Text(Self.format(seconds)).accessibilityLabel("Time \(Self.format(seconds))")
        }
    }

    private var pausedPanel: some View {
        VStack(spacing: 16) {
            Image(systemName: "pause.circle.fill")
                .font(.system(size: 64))
                .foregroundStyle(.tint)
                .accessibilityHidden(true)
            Text("Paused").font(.largeTitle.bold())
            Button {
                game.resume()
            } label: {
                Label("Resume", systemImage: "play.fill").font(.headline).frame(maxWidth: 200)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 16))
    }

    private func controls(_ engine: SudokuEngine) -> some View {
        VStack(spacing: 12) {
            HStack(spacing: 24) {
                Button {
                    game.erase()
                } label: {
                    Label("Erase", systemImage: "eraser")
                }
                Button {
                    game.isNotesMode.toggle()
                } label: {
                    Label(game.isNotesMode ? "Notes On" : "Notes Off",
                          systemImage: game.isNotesMode ? "pencil.circle.fill" : "pencil.circle")
                }
            }
            .buttonStyle(.bordered)

            HStack(spacing: 6) {
                ForEach(1...9, id: \.self) { d in
                    let done = engine.correctCount(of: d) == 9
                    Button {
                        game.enter(d)
                    } label: {
                        Text("\(d)")
                            .font(.title2.weight(.semibold))
                            .frame(maxWidth: .infinity, minHeight: 48)
                    }
                    .buttonStyle(.bordered)
                    .disabled(done)
                    .opacity(done ? 0.3 : 1)
                    .accessibilityLabel(game.isNotesMode ? "Note \(d)" : "\(d)")
                }
            }
        }
    }

    private func winCard(_ engine: SudokuEngine) -> some View {
        let seconds = Int(game.elapsed(at: .now))
        return VStack(spacing: 12) {
            Text("Solved!").font(.largeTitle.bold())
            Text("\(engine.difficulty.title) · \(Self.format(seconds)) · \(plural(engine.mistakes, "mistake"))")
                .foregroundStyle(.secondary)
            Button("Play Again") { Task { await game.newGame(engine.difficulty) } }
                .buttonStyle(.borderedProminent)
        }
        .padding(32)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 24))
        .shadow(radius: 20)
    }

    static func format(_ seconds: Int) -> String {
        String(format: "%d:%02d", seconds / 60, seconds % 60)
    }
}

struct SudokuBoardView: View {
    let engine: SudokuEngine
    let selectedCell: Int?
    let onSelect: (Int) -> Void

    var body: some View {
        GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height)
            let cs = side / 9
            ZStack(alignment: .topLeading) {
                ForEach(0..<81, id: \.self) { i in
                    cell(i, size: cs)
                        .frame(width: cs, height: cs)
                        .contentShape(Rectangle())
                        .onTapGesture { onSelect(i) }
                        .offset(x: CGFloat(i % 9) * cs, y: CGFloat(i / 9) * cs)
                }
                Canvas { ctx, size in
                    for k in 0...9 {
                        let p = CGFloat(k) * size.width / 9
                        var path = Path()
                        path.move(to: CGPoint(x: p, y: 0)); path.addLine(to: CGPoint(x: p, y: size.height))
                        path.move(to: CGPoint(x: 0, y: p)); path.addLine(to: CGPoint(x: size.width, y: p))
                        ctx.stroke(path, with: .color(.primary.opacity(k % 3 == 0 ? 0.9 : 0.25)),
                                   lineWidth: k % 3 == 0 ? 2 : 0.5)
                    }
                }
                .allowsHitTesting(false)
            }
            .frame(width: side, height: side)
        }
        .aspectRatio(1, contentMode: .fit)
    }

    private func cell(_ i: Int, size: CGFloat) -> some View {
        let value = engine.values[i]
        let given = engine.isGiven(i)
        let conflict = engine.hasConflict(at: i)
        let wrong = value != 0 && !given && value != engine.solution[i]

        return ZStack {
            background(for: i)
            if value != 0 {
                Text("\(value)")
                    .font(.system(size: size * 0.6, weight: given ? .bold : .regular, design: .rounded))
                    .foregroundStyle(conflict || wrong ? Color.red : (given ? Color.primary : Color.accentColor))
            } else if !engine.notes[i].isEmpty {
                notesGrid(engine.notes[i], size: size)
            }
        }
        .accessibilityElement()
        .accessibilityLabel("Row \(i / 9 + 1), column \(i % 9 + 1), \(value == 0 ? "empty" : "\(value)")\(given ? ", given" : "")")
        .accessibilityAddTraits(selectedCell == i ? [.isSelected, .isButton] : .isButton)
    }

    private func background(for i: Int) -> Color {
        guard let s = selectedCell else { return .clear }
        if s == i { return .accentColor.opacity(0.35) }
        let v = engine.values[s]
        if v != 0 && engine.values[i] == v { return .accentColor.opacity(0.2) }
        if SudokuEngine.peers[s].contains(i) { return .secondary.opacity(0.12) }
        return .clear
    }

    private func notesGrid(_ notes: Set<Int>, size: CGFloat) -> some View {
        VStack(spacing: 0) {
            ForEach(0..<3, id: \.self) { r in
                HStack(spacing: 0) {
                    ForEach(1...3, id: \.self) { c in
                        let d = r * 3 + c
                        Text(notes.contains(d) ? "\(d)" : " ")
                            .font(.system(size: size * 0.22))
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
            }
        }
        .padding(2)
    }
}

#Preview {
    NavigationStack { SudokuView() }
}

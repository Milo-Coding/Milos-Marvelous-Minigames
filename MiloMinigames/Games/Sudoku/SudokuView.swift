import SwiftUI

struct SudokuView: View {
    @State private var game = SudokuGame()
    @AppStorage("sudoku.difficulty") private var difficulty: SudokuDifficulty = .easy
    @State private var showsResult = false
    @Environment(\.scenePhase) private var scenePhase

    static let tint = Color(red: 0.22, green: 0.36, blue: 0.78)

    static let rules = """
        Fill the grid so that every row, every column and every 3×3 box holds each digit from 1 to 9 once. Every puzzle has exactly one solution.

        • Tap a cell, then a digit. Tap the same digit again to take it out.
        • Turn on Notes to pencil in the digits a cell could still be.
        • A wrong digit turns red and counts as a mistake, even if you undo it.

        Each difficulty keeps your fastest time. Expert puzzles can't be solved by looking for single digits alone.
        """

    var body: some View {
        Group {
            if game.isGenerating {
                ProgressView("Writing a puzzle…")
            } else if let engine = game.engine {
                playing(engine)
            } else {
                RunStartView(gameID: SudokuGame.gameID, title: "Sudoku", tint: Self.tint, rules: Self.rules, best: 0,
                             saved: game.pendingSave.map { "\($0.engine.difficulty.title) · \(clockText($0.elapsed))" },
                             onResume: game.resumeSave, onPlay: { Task { await game.newGame(difficulty) } }) {
                    OptionCard(title: "Difficulty", note: game.bestTime(difficulty).map { "Fastest \(difficulty.title): \(clockText($0))" } ?? "No \(difficulty.title) puzzle solved yet.") {
                        ToyPicker(options: SudokuDifficulty.allCases.map { ($0, $0.title) }, selection: $difficulty, tint: Self.tint, isTight: true)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { PaperBackdrop().ignoresSafeArea() }
        .navigationTitle(game.engine?.difficulty.title ?? "Sudoku")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if game.canPause && !game.isPaused { PauseButton { game.pause() } }
        }
        .onAppear { game.loadSave() }
        .onDisappear { game.appDidLeave() }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { game.appDidLeave() }
        }
    }

    private func playing(_ engine: SudokuEngine) -> some View {
        VStack(spacing: 16) {
            HStack {
                Label(plural(engine.mistakes, "mistake"), systemImage: "xmark")
                    .foregroundStyle(engine.mistakes > 0 ? AnyShapeStyle(Color.redInk) : AnyShapeStyle(.secondary))
                Spacer()
                elapsed
            }
            .font(.system(.headline, design: .rounded, weight: .bold).monospacedDigit())

            Spacer(minLength: 0)
            SudokuBoardView(engine: engine, selectedCell: game.selectedCell, completed: game.completed) { game.selectedCell = $0 }
            Spacer(minLength: 0)
            controls(engine)
        }
        .padding()
        .allowsHitTesting(!engine.isFinished)
        .accessibilityHidden(game.isPaused || showsResult)
        .sensoryFeedback(.error, trigger: engine.mistakes) { $1 > $0 }
        .sensoryFeedback(.impact(weight: .medium), trigger: game.completed?.id)
        .overlay {
            if game.isPaused && game.canPause {
                PauseMenu(tint: Self.tint, summary: "\(engine.difficulty.title) · \(engine.values.count { $0 != 0 }) of 81 filled", rules: Self.rules,
                          onResume: game.resume, onRestart: game.restart, restartLosesRun: true)
            } else if showsResult && engine.isFinished {
                winCard(engine)
            }
        }
        .task(id: engine.isFinished) {
            showsResult = false
            guard engine.isFinished else { return }
            try? await Task.sleep(for: .seconds(0.9))
            if !Task.isCancelled { withAnimation { showsResult = true } }
        }
    }

    private var elapsed: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let time = clockText(game.elapsed(at: context.date).rounded(.down))
            Label(time, systemImage: "clock").accessibilityLabel("Time \(time)")
        }
    }

    private func controls(_ engine: SudokuEngine) -> some View {
        VStack(spacing: 14) {
            HStack(spacing: 10) {
                Button(action: game.undo) { Label("Undo", systemImage: "arrow.uturn.backward") }
                    .buttonStyle(ToyButtonStyle(kind: .plain)).disabled(!engine.canUndo)
                Button(action: game.erase) { Label("Erase", systemImage: "eraser") }
                    .buttonStyle(ToyButtonStyle(kind: .plain))
                Button { game.isNotesMode.toggle() } label: { Label("Notes", systemImage: "pencil") }
                    .buttonStyle(ToyButtonStyle(tint: Self.tint, kind: game.isNotesMode ? .main : .plain))
                    .accessibilityValue(game.isNotesMode ? "On" : "Off")
            }
            .lineLimit(1).minimumScaleFactor(0.7)

            HStack(spacing: 5) {
                ForEach(1...9, id: \.self) { d in
                    let left = 9 - engine.correctCount(of: d)
                    Button { game.enter(d) } label: {
                        VStack(spacing: -4) {
                            Text("\(d)").font(.ink(28)).foregroundStyle(Color.ink)
                            Text("\(left)").font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, minHeight: 58)
                        .background(Color.paper, in: RoundedRectangle(cornerRadius: 10))
                        .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(Color.ink.opacity(game.isNotesMode ? 0.9 : 0.35), style: StrokeStyle(lineWidth: 1.5, dash: game.isNotesMode ? [4, 3] : [])) }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(left == 0)
                    .opacity(left == 0 ? 0.25 : 1)
                    .accessibilityLabel(game.isNotesMode ? "Note \(d)" : "\(d)")
                    .accessibilityValue("\(left) left")
                }
            }
        }
    }

    private func winCard(_ engine: SudokuEngine) -> some View {
        let time = game.elapsed(at: .now).rounded(.down)
        return ToyCard {
            Text("Solved!").font(.system(.largeTitle, design: .rounded, weight: .heavy))
            if game.isNewBest {
                Label("New Best!", systemImage: "crown.fill")
                    .font(.system(.headline, design: .rounded, weight: .heavy)).foregroundStyle(.white)
                    .padding(.horizontal, 14).padding(.vertical, 5)
                    .background(.orange.gradient, in: Capsule())
            }
            Text(clockText(time)).font(.system(size: 56, weight: .heavy, design: .rounded).monospacedDigit()).foregroundStyle(Self.tint)
            Text([engine.difficulty.title, plural(engine.mistakes, "mistake"), game.isNewBest ? nil : game.bestTime(engine.difficulty).map { "Best \(clockText($0))" }]
                .compactMap { $0 }.joined(separator: " · "))
                .foregroundStyle(.secondary).padding(.bottom, 4)
            Button { Task { await game.newGame(engine.difficulty) } } label: { Label("New Puzzle", systemImage: "plus") }.buttonStyle(ToyButtonStyle(tint: Self.tint))
            Button(action: game.showStart) { Label("Done", systemImage: "house.fill") }.buttonStyle(ToyButtonStyle(kind: .plain))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { Color.black.opacity(0.35).ignoresSafeArea() }
        .transition(.opacity)
        .onAppear { Sound.win.play() }
    }
}

/// The printed grid, with the player's digits written in.
struct SudokuBoardView: View {
    let engine: SudokuEngine
    let selectedCell: Int?
    /// A row, column or box just filled in.
    let completed: (id: Int, cells: Set<Int>)?
    let onSelect: (Int) -> Void
    @State private var glow = 0.0

    var body: some View {
        GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height)
            let cs = side / 9
            ZStack(alignment: .topLeading) {
                Color.paper.shadow(color: .black.opacity(0.25), radius: 6, y: 3)
                ForEach(0..<81, id: \.self) { i in
                    cell(i, size: cs)
                        .frame(width: cs, height: cs)
                        .contentShape(Rectangle())
                        .onTapGesture { onSelect(i) }
                        .offset(x: CGFloat(i % 9) * cs, y: CGFloat(i / 9) * cs)
                }
                Canvas { ctx, size in
                    for k in [1, 2, 4, 5, 7, 8, 0, 3, 6, 9] {
                        let p = CGFloat(k) * cs, heavy = k % 3 == 0
                        var path = Path.ink(from: CGPoint(x: p, y: 0), to: CGPoint(x: p, y: side), seed: k, wobble: 0.7)
                        path.addInk(from: CGPoint(x: 0, y: p), to: CGPoint(x: side, y: p), seed: k + 20, wobble: 0.7)
                        ctx.stroke(path, with: .color(.print.opacity(heavy ? 0.9 : 0.28)), style: StrokeStyle(lineWidth: heavy ? 2.5 : 1, lineCap: .round))
                    }
                }
                .allowsHitTesting(false)
            }
            .frame(width: side, height: side)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .aspectRatio(1, contentMode: .fit)
        .onChange(of: completed?.id) { _, id in
            guard id != nil else { return }
            glow = 1
            withAnimation(.easeOut(duration: 0.9)) { glow = 0 }
        }
    }

    private func cell(_ i: Int, size: CGFloat) -> some View {
        let value = engine.values[i]
        let given = engine.isGiven(i)
        let wrong = value != 0 && !given && value != engine.solution[i]
        let clashes = given && engine.hasConflict(at: i)

        return ZStack {
            background(for: i)
            if completed?.cells.contains(i) == true { Color.green.opacity(0.55 * glow) }
            if value != 0 {
                Text("\(value)")
                    .font(given ? .system(size: size * 0.6, weight: .semibold, design: .serif) : .ink(size * 0.68))
                    .foregroundStyle(wrong || clashes ? Color.redInk : given ? .print : .ink)
                    .fixedSize()
                    .frame(width: size, height: size)
                    .transition(.scale(scale: 1.5).combined(with: .opacity))
                if wrong {
                    Path.ink(from: CGPoint(x: size * 0.2, y: size * 0.78), to: CGPoint(x: size * 0.8, y: size * 0.24), seed: i)
                        .stroke(Color.redInk, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                }
            } else if !engine.notes[i].isEmpty {
                notesGrid(engine.notes[i], size: size)
            }
        }
        .animation(.spring(duration: 0.2), value: value)
        .accessibilityElement()
        .accessibilityLabel("Row \(i / 9 + 1), column \(i % 9 + 1), \(value == 0 ? "empty" : "\(value)")\(given ? ", given" : wrong ? ", wrong" : "")")
        .accessibilityAddTraits(selectedCell == i ? [.isSelected, .isButton] : .isButton)
    }

    private func background(for i: Int) -> Color {
        let box = (i / 27 + i % 9 / 3) % 2 == 0 ? Color.clear : Color.print.opacity(0.035)
        guard let s = selectedCell else { return box }
        if s == i { return .highlighter }
        let v = engine.values[s]
        if v != 0 && engine.values[i] == v { return .highlighter.opacity(0.5) }
        if SudokuEngine.peers[s].contains(i) { return .print.opacity(0.09) }
        return box
    }

    private func notesGrid(_ notes: Set<Int>, size: CGFloat) -> some View {
        let v = selectedCell.map { engine.values[$0] } ?? 0
        return VStack(spacing: 0) {
            ForEach(0..<3, id: \.self) { r in
                HStack(spacing: 0) {
                    ForEach(1...3, id: \.self) { c in
                        let d = r * 3 + c
                        Text(notes.contains(d) ? "\(d)" : " ")
                            .font(.system(size: size * 0.25, weight: d == v ? .heavy : .medium, design: .rounded))
                            .foregroundStyle(d == v ? Color.ink : .secondary)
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

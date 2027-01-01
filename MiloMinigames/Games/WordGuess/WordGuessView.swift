import SwiftUI

struct WordGuessView: View {
    typealias Engine = WordGuessEngine
    typealias Mark = Engine.Mark

    @State private var game = WordGuessGame()
    @State private var isPaused = false
    @State private var confirmAbandon = false
    @Environment(\.dismiss) private var dismiss

    static let tint = Color(red: 0.36, green: 0.64, blue: 0.36)

    static func color(_ mark: Mark) -> Color {
        switch mark {
        case .correct: Color(red: 0.36, green: 0.64, blue: 0.36)
        case .present: Color(red: 0.84, green: 0.68, blue: 0.20)
        case .absent: Color(white: 0.48)
        }
    }

    static func spoken(_ mark: Mark) -> String {
        switch mark {
        case .correct: "right spot"
        case .present: "wrong spot"
        case .absent: "not in word"
        }
    }

    static let rules = "Find the hidden word in 6 tries. Each guess must be a real word. Green letters are in the right spot, yellow letters are in the word but in another spot, and gray letters aren't in the word. Easy words have 4 letters, Medium 5 and Hard 6."

    var body: some View {
        Group {
            if let engine = game.engine {
                playing(engine)
            } else {
                PuzzleSetupView(
                    gameID: WordGuessGame.gameID,
                    rules: Self.rules + "\n\n" + statsLine,
                    savedSummary: game.pendingSave.map { "\($0.difficulty.title) · \($0.length) letters · Guess \($0.guesses.count + 1) of \(Engine.maxGuesses)" },
                    startNeedsConfirmation: game.newGameNeedsConfirmation,
                    onResume: game.resumeSave,
                    onStart: { game.abandon(); game.newGame($0) }
                )
            }
        }
        .navigationTitle("Word Guess")
        .navigationBarTitleDisplayMode(.inline)
        .pauseMenu(isPaused: $isPaused, canPause: game.engine.map { !$0.isOver } ?? false, tint: .green,
                   summary: game.engine.map { "Guess \($0.guesses.count + 1) of \(Engine.maxGuesses)" } ?? "", rules: Self.rules, onRestart: { if let d = game.engine?.difficulty { game.newGame(d) } }, restartLosesRun: true)
        .toolbar {
            if game.engine != nil {
                Button("New Game") {
                    if game.newGameNeedsConfirmation {
                        confirmAbandon = true
                    } else {
                        game.abandon()
                    }
                }
            }
        }
        .confirmationDialog("Abandon current game?", isPresented: $confirmAbandon, titleVisibility: .visible) {
            Button("Abandon Game", role: .destructive) { game.abandon() }
        }
        .onAppear { game.loadSave() }
        .onDisappear { game.persist() }
    }

    private var statsLine: String {
        "Win Run — " + PuzzleDifficulty.allCases.map { d in
            let s = game.stats(d)
            return "\(d.title) \(s.winRun) (best \(s.longestWinRun))"
        }.joined(separator: " · ")
    }

    private func playing(_ engine: Engine) -> some View {
        VStack(spacing: 16) {
            board(engine)
                .frame(maxHeight: .infinity)
            KeyboardView(marks: engine.keyMarks,
                         onLetter: game.type, onDelete: game.deleteLetter, onEnter: game.submit)
                .disabled(engine.isOver)
        }
        .padding()
        .overlay(alignment: .top) {
            if let message = game.message {
                Text(message)
                    .font(.headline)
                    .foregroundStyle(.background)
                    .padding(.horizontal, 16).padding(.vertical, 10)
                    .background(.primary, in: RoundedRectangle(cornerRadius: 10))
                    .padding(.top, 8)
                    .transition(.opacity.combined(with: .move(edge: .top)))
                    .accessibilityAddTraits(.isStaticText)
            }
        }
        .animation(.easeOut(duration: 0.2), value: game.message)
        .sensoryFeedback(.error, trigger: game.shakes)
        .sensoryFeedback(.success, trigger: engine.isWon) { _, won in won }
        .overlay {
            if engine.isOver, let stats = game.finalStats {
                endCard(engine, stats)
                    .transition(.scale.combined(with: .opacity))
            }
        }
        .animation(.spring(duration: 0.4).delay(engine.isOver ? 0.9 : 0), value: engine.isOver)
    }

    // MARK: - Board

    private func board(_ engine: Engine) -> some View {
        GeometryReader { geo in
            let gap: CGFloat = 6
            let n = CGFloat(engine.length), rows = CGFloat(Engine.maxGuesses)
            let side = floor(min(68, (geo.size.width - gap * (n - 1)) / n, (geo.size.height - gap * (rows - 1)) / rows))
            let marks = engine.rows
            VStack(spacing: gap) {
                ForEach(0..<Engine.maxGuesses, id: \.self) { r in
                    let isCurrent = r == engine.guesses.count
                    HStack(spacing: gap) {
                        ForEach(0..<engine.length, id: \.self) { c in
                            let letter: Character? = r < engine.guesses.count
                                ? Array(engine.guesses[r])[c]
                                : isCurrent && c < engine.current.count ? Array(engine.current)[c] : nil
                            TileView(letter: letter, mark: r < marks.count ? marks[r][c] : nil,
                                     side: side, revealDelay: Double(c) * 0.15)
                        }
                    }
                    .modifier(RowShake(amount: CGFloat(game.shakes), active: isCurrent))
                    .animation(.linear(duration: 0.4), value: game.shakes)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(rowLabel(engine, row: r, marks: marks))
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
    }

    private func rowLabel(_ engine: Engine, row r: Int, marks: [[Mark]]) -> String {
        if r < engine.guesses.count {
            let word = engine.guesses[r]
            return "Guess \(r + 1), \(word): " + zip(word, marks[r]).map { "\($0.0.uppercased()) \(Self.spoken($0.1))" }.joined(separator: ", ")
        }
        if r == engine.guesses.count, !engine.current.isEmpty {
            return "Typing \(engine.current.uppercased())"
        }
        return "Guess \(r + 1), empty"
    }

    // MARK: - End

    private func endCard(_ engine: Engine, _ stats: WordGuessStats) -> some View {
        VStack(spacing: 14) {
            Text(engine.isWon ? "You got it!" : "Out of tries").font(.largeTitle.bold())
            if engine.isWon {
                Text(engine.guesses.count == 1 ? "In 1 try" : "In \(engine.guesses.count) tries")
                    .foregroundStyle(.secondary)
            } else {
                VStack(spacing: 4) {
                    Text("The word was").foregroundStyle(.secondary)
                    Text(engine.answer.uppercased())
                        .font(.system(size: 34, weight: .heavy, design: .rounded))
                        .foregroundStyle(Self.tint)
                }
            }
            HStack(spacing: 18) {
                statBox("Played", "\(stats.played)")
                statBox("Win %", "\(stats.winPercent)")
                statBox("Win Run", "\(stats.winRun)")
                statBox("Longest", "\(stats.longestWinRun)")
            }
            .padding(.vertical, 4)
            Text(engine.difficulty.title + " · \(engine.length) letters").font(.caption).foregroundStyle(.secondary)
            Button("Play Again") { game.newGame(engine.difficulty) }
                .buttonStyle(.borderedProminent)
                .tint(Self.tint)
                .font(.headline)
            Button("Back to Library") { dismiss() }
        }
        .padding(28)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 24))
        .shadow(radius: 20)
        .padding()
        .accessibilityElement(children: .contain)
    }

    private func statBox(_ label: String, _ value: String) -> some View {
        VStack(spacing: 2) {
            Text(value).font(.title2.bold().monospacedDigit())
            Text(label).font(.caption2).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}

/// One letter square. Once marked it turns over to show its color.
private struct TileView: View {
    let letter: Character?
    let mark: WordGuessEngine.Mark?
    let side: CGFloat
    let revealDelay: Double
    @State private var shown: WordGuessEngine.Mark?
    @State private var angle = 0.0

    var body: some View {
        let color = shown.map(WordGuessView.color)
        ZStack {
            RoundedRectangle(cornerRadius: 6)
                .fill(color ?? .clear)
            RoundedRectangle(cornerRadius: 6)
                .strokeBorder(color ?? (letter == nil ? Color.secondary.opacity(0.3) : .secondary), lineWidth: 2)
            if let letter {
                Text(letter.uppercased())
                    .font(.system(size: side * 0.55, weight: .bold, design: .rounded))
                    .foregroundStyle(color == nil ? Color.primary : .white)
            }
        }
        .frame(width: side, height: side)
        .rotation3DEffect(.degrees(angle), axis: (1, 0, 0))
        .onAppear { shown = mark }
        .onChange(of: mark) { _, m in
            guard let m else {
                shown = nil
                return
            }
            Task {
                try? await Task.sleep(for: .seconds(revealDelay))
                withAnimation(.easeIn(duration: 0.15)) { angle = 90 }
                try? await Task.sleep(for: .seconds(0.15))
                shown = m
                withAnimation(.easeOut(duration: 0.15)) { angle = 0 }
            }
        }
    }
}

/// Shakes sideways each time `amount` goes up by one.
private struct RowShake: GeometryEffect {
    var amount: CGFloat
    var active: Bool
    var animatableData: CGFloat {
        get { amount }
        set { amount = newValue }
    }

    func effectValue(size: CGSize) -> ProjectionTransform {
        ProjectionTransform(CGAffineTransform(translationX: active ? 10 * sin(amount * .pi * 6) : 0, y: 0))
    }
}

/// The on-screen keyboard; each key takes the best color its letter has earned.
private struct KeyboardView: View {
    let marks: [Character: WordGuessEngine.Mark]
    let onLetter: (Character) -> Void
    let onDelete: () -> Void
    let onEnter: () -> Void

    static let rows = ["qwertyuiop", "asdfghjkl", "zxcvbnm"]

    var body: some View {
        GeometryReader { geo in
            let gap: CGFloat = 6
            let key = (geo.size.width - gap * 9) / 10
            VStack(spacing: 8) {
                ForEach(Self.rows, id: \.self) { row in
                    HStack(spacing: gap) {
                        if row == Self.rows[2] {
                            wideKey("Enter", width: key * 1.5 + gap / 2, action: onEnter)
                                .accessibilityLabel("Enter guess")
                        }
                        ForEach(Array(row), id: \.self) { ch in
                            letterKey(ch, width: key)
                        }
                        if row == Self.rows[2] {
                            wideKey(Image(systemName: "delete.left"), width: key * 1.5 + gap / 2, action: onDelete)
                                .accessibilityLabel("Delete letter")
                        }
                    }
                }
            }
            .frame(width: geo.size.width)
        }
        .frame(height: 3 * 56 + 2 * 8)
    }

    private func letterKey(_ ch: Character, width: CGFloat) -> some View {
        let mark = marks[ch]
        return Button { onLetter(ch) } label: {
            Text(ch.uppercased())
                .font(.system(size: 20, weight: .semibold, design: .rounded))
                .frame(width: width, height: 56)
                .foregroundStyle(mark == nil ? Color.primary : .white)
                .background(mark.map(WordGuessView.color) ?? Color.secondary.opacity(0.22),
                            in: RoundedRectangle(cornerRadius: 6))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(ch.uppercased() + (mark.map { ", " + WordGuessView.spoken($0) } ?? ""))
    }

    private func wideKey(_ label: some View, width: CGFloat, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            label
                .font(.system(size: 15, weight: .semibold))
                .frame(width: width, height: 56)
                .foregroundStyle(.primary)
                .background(Color.secondary.opacity(0.32), in: RoundedRectangle(cornerRadius: 6))
        }
        .buttonStyle(.plain)
    }

    private func wideKey(_ title: String, width: CGFloat, action: @escaping () -> Void) -> some View {
        wideKey(Text(title), width: width, action: action)
    }
}

#Preview {
    NavigationStack { WordGuessView() }
}

import SwiftUI

struct WordGuessView: View {
    typealias Engine = WordGuessEngine
    typealias Mark = Engine.Mark

    @State private var game = WordGuessGame()
    @AppStorage("wordGuess.length") private var length = 5
    @State private var isPaused = false
    @State private var showsResult = false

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

    static let rules = """
        Find the hidden word in 6 tries. Each guess must be a real word, and its letters are marked:

        • Green square: the right letter in the right spot.
        • Yellow circle: in the word, but in another spot.
        • Crossed out in gray: not in the word.

        Pick 4, 5 or 6 letters. Each length counts its own wins in a row.
        """

    var body: some View {
        Group {
            if let engine = game.engine {
                playing(engine)
            } else {
                let stats = game.stats(length)
                RunStartView(gameID: WordGuessGame.gameID, title: "Word Guess", tint: Self.tint, rules: Self.rules, best: 0,
                             saved: game.pendingSave.map { "\($0.length) letters · Guess \($0.guesses.count + 1) of \(Engine.maxGuesses)" },
                             onResume: game.resumeSave, onPlay: { game.newGame(length) }) {
                    OptionCard(title: "Letters", note: stats.played == 0 ? "No \(length)-letter words played yet."
                               : "\(stats.won) of \(stats.played) won · Win Run \(stats.winRun) · Longest \(stats.longestWinRun)") {
                        ToyPicker(options: Engine.lengths.map { ($0, "\($0)") }, selection: $length, tint: Self.tint)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { PaperBackdrop().ignoresSafeArea() }
        .navigationTitle("Word Guess")
        .navigationBarTitleDisplayMode(.inline)
        .pauseMenu(isPaused: $isPaused, canPause: game.engine.map { !$0.isOver } ?? false, tint: Self.tint,
                   summary: game.engine.map { "Guess \($0.guesses.count + 1) of \(Engine.maxGuesses)" } ?? "", rules: Self.rules,
                   onRestart: { if let n = game.engine?.length { game.newGame(n) } }, restartLosesRun: game.engine?.hasStarted ?? false)
        .onAppear { game.loadSave() }
        .onDisappear { game.persist() }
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
        .accessibilityHidden(showsResult)
        .overlay(alignment: .top) {
            if let message = game.message {
                Text(message)
                    .font(.ink(20))
                    .foregroundStyle(Color.paper)
                    .padding(.horizontal, 16).padding(.vertical, 6)
                    .background(Color.print, in: RoundedRectangle(cornerRadius: 10))
                    .padding(.top, 8)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .animation(.easeOut(duration: 0.2), value: game.message)
        .sensoryFeedback(.error, trigger: game.shakes)
        .sensoryFeedback(.success, trigger: engine.isWon) { _, won in won }
        .overlay { if showsResult, engine.isOver, let stats = game.finalStats { endCard(engine, stats) } }
        .task(id: engine.isOver) {
            showsResult = false
            guard engine.isOver else { return }
            // The last row turns over first.
            try? await Task.sleep(for: .seconds(0.9 + 0.15 * Double(engine.length)))
            if !Task.isCancelled { withAnimation { showsResult = true } }
        }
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
                                     side: side, column: c)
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
        ToyCard {
            Text(engine.isWon ? "You Got It!" : "Out of Tries").font(.system(.largeTitle, design: .rounded, weight: .heavy)).minimumScaleFactor(0.6).lineLimit(1)
            Text(engine.isWon ? "In \(plural(engine.guesses.count, "try", "tries"))" : "The word was").foregroundStyle(.secondary)
            if !engine.isWon { Text(engine.answer.uppercased()).font(.ink(34)).foregroundStyle(Self.tint) }
            HStack(spacing: 14) {
                statBox("Played", "\(stats.played)")
                statBox("Win %", "\(stats.winPercent)")
                statBox("Win Run", "\(stats.winRun)")
                statBox("Longest", "\(stats.longestWinRun)")
            }
            TriesChart(stats: stats, latest: engine.isWon ? engine.guesses.count : nil).padding(.vertical, 4)
            Button { game.newGame(engine.length) } label: { Label("New Word", systemImage: "plus") }.buttonStyle(ToyButtonStyle(tint: Self.tint))
            Button(action: game.showStart) { Label("Done", systemImage: "house.fill") }.buttonStyle(ToyButtonStyle(kind: .plain))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { Color.black.opacity(0.35).ignoresSafeArea() }
        .transition(.opacity)
        .onAppear { (engine.isWon ? Sound.win : .lose).play() }
    }

    private func statBox(_ label: String, _ value: String) -> some View {
        VStack(spacing: 0) {
            Text(value).font(.system(.title2, design: .rounded, weight: .heavy).monospacedDigit())
            Text(label).font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}

/// How many words were found in 1, 2, 3… tries.
private struct TriesChart: View {
    let stats: WordGuessStats
    /// The game just won.
    let latest: Int?

    var body: some View {
        let most = max(1, (1...WordGuessEngine.maxGuesses).map(stats.wins).max() ?? 1)
        VStack(spacing: 3) {
            ForEach(1...WordGuessEngine.maxGuesses, id: \.self) { n in
                let wins = stats.wins(in: n)
                HStack(spacing: 6) {
                    Text("\(n)").frame(width: 12)
                    GeometryReader { geo in
                        Text("\(wins)")
                            .padding(.horizontal, 6)
                            .frame(width: max(22, geo.size.width * CGFloat(wins) / CGFloat(most)), height: geo.size.height, alignment: .trailing)
                            .foregroundStyle(n == latest ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
                            .background(n == latest ? AnyShapeStyle(WordGuessView.tint) : AnyShapeStyle(.primary.opacity(0.12)), in: RoundedRectangle(cornerRadius: 5))
                    }
                }
                .frame(height: 18)
                .accessibilityElement()
                .accessibilityLabel("\(plural(wins, "win")) in \(plural(n, "try", "tries"))")
            }
        }
        .font(.caption.bold().monospacedDigit())
    }
}

/// How a marked letter is filled in. Each mark has its own shape as well as
/// its own color.
private struct MarkShape: View {
    let mark: WordGuessEngine.Mark

    var body: some View {
        let color = WordGuessView.color(mark)
        GeometryReader { geo in
            let s = geo.size
            switch mark {
            case .correct: RoundedRectangle(cornerRadius: 7).fill(color.gradient)
            case .present: RoundedRectangle(cornerRadius: min(s.width, s.height) / 2).fill(color.gradient)
            case .absent:
                RoundedRectangle(cornerRadius: 7).fill(color.opacity(0.35))
                Path.ink(from: CGPoint(x: s.width * 0.14, y: s.height * 0.82), to: CGPoint(x: s.width * 0.86, y: s.height * 0.18), seed: 4)
                    .stroke(color, style: StrokeStyle(lineWidth: 2, lineCap: .round))
            }
        }
    }
}

/// One letter square. Once marked it turns over to show its color.
private struct TileView: View {
    let letter: Character?
    let mark: WordGuessEngine.Mark?
    let side: CGFloat
    let column: Int
    @State private var shown: WordGuessEngine.Mark?
    @State private var angle = 0.0

    var body: some View {
        ZStack {
            if let shown {
                MarkShape(mark: shown)
            } else {
                RoundedRectangle(cornerRadius: 7).fill(Color.paper)
                RoundedRectangle(cornerRadius: 7).strokeBorder(Color.print.opacity(letter == nil ? 0.25 : 0.8), lineWidth: 2)
            }
            if let letter {
                Text(letter.uppercased())
                    .font(.ink(side * 0.6))
                    .foregroundStyle(shown == nil ? Color.ink : shown == .absent ? .print.opacity(0.75) : .white)
                    .fixedSize()
                    .transition(.scale(scale: 1.6).combined(with: .opacity))
            }
        }
        .frame(width: side, height: side)
        .animation(.spring(duration: 0.18), value: letter)
        .rotation3DEffect(.degrees(angle), axis: (1, 0, 0))
        .onAppear { shown = mark }
        .onChange(of: mark) { _, m in
            guard let m else {
                shown = nil
                return
            }
            Task {
                try? await Task.sleep(for: .seconds(Double(column) * 0.15))
                withAnimation(.easeIn(duration: 0.15)) { angle = 90 }
                try? await Task.sleep(for: .seconds(0.15))
                shown = m
                if m != .absent { Sound.pop(m == .correct ? column + 2 : 1).play() }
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
                .font(.system(size: 21, weight: .bold, design: .rounded))
                .frame(width: width, height: 54)
                .foregroundStyle(mark == nil ? Color.print : mark == .absent ? .print.opacity(0.5) : .white)
                .background { if let mark { MarkShape(mark: mark) } else { KeyCap() } }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(ch.uppercased() + (mark.map { ", " + WordGuessView.spoken($0) } ?? ""))
    }

    private func wideKey(_ label: some View, width: CGFloat, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            label
                .font(.system(size: 15, weight: .bold, design: .rounded))
                .frame(width: width, height: 54)
                .foregroundStyle(Color.print)
                .background { KeyCap() }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func wideKey(_ title: String, width: CGFloat, action: @escaping () -> Void) -> some View {
        wideKey(Text(title), width: width, action: action)
    }
}

private struct KeyCap: View {
    var body: some View {
        RoundedRectangle(cornerRadius: 7).fill(Color.paper)
            .overlay { RoundedRectangle(cornerRadius: 7).strokeBorder(Color.print.opacity(0.35), lineWidth: 1.5) }
            .shadow(color: .black.opacity(0.18), radius: 0, y: 2)
    }
}

#Preview {
    NavigationStack { WordGuessView() }
}

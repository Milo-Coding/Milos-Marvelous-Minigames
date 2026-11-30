import Foundation

/// The words Word Guess picks from and accepts.
struct WordList: Sendable {
    /// Common words the hidden word is picked from, by length.
    let answers: [Int: [String]]
    /// Every word a guess may be, of any length.
    let allowed: Set<String>

    init(answers: [String], allowed: [String]) {
        self.answers = Dictionary(grouping: answers, by: \.count)
        self.allowed = Set(allowed).union(answers)
    }

    func isWord(_ w: String) -> Bool { allowed.contains(w) }

    /// The lists bundled with the app.
    static let bundled: WordList = {
        func load(_ name: String) -> [String] {
            guard let url = Bundle.main.url(forResource: name, withExtension: "txt"),
                  let text = try? String(contentsOf: url, encoding: .utf8) else {
                assertionFailure("Missing \(name).txt")
                return []
            }
            return text.split(separator: "\n").map(String.init)
        }
        return WordList(answers: load("WordGuessAnswers"), allowed: load("WordGuessAllowed"))
    }()
}

/// Word Guess: find the hidden word in 6 tries. Each guess must be a real
/// word; its letters are marked in the right spot, in the word but elsewhere,
/// or not in the word. Easy, Medium and Hard use 4, 5 and 6 letters.
struct WordGuessEngine: Codable, Equatable, Sendable {
    static let maxGuesses = 6

    /// What a guessed letter tells you, from least to most.
    enum Mark: Int, Codable, Comparable, Sendable {
        /// Not in the word (or not as many times as guessed).
        case absent
        /// In the word, in another spot.
        case present
        /// In the word, in this spot.
        case correct

        static func < (a: Mark, b: Mark) -> Bool { a.rawValue < b.rawValue }
    }

    enum Submission: Equatable, Sendable {
        case accepted
        case tooShort
        case notAWord
    }

    static func length(_ d: PuzzleDifficulty) -> Int {
        switch d {
        case .easy: 4
        case .medium: 5
        case .hard: 6
        }
    }

    let difficulty: PuzzleDifficulty
    let answer: String
    private(set) var guesses: [String] = []
    /// The guess being typed.
    private(set) var current = ""

    var length: Int { answer.count }
    var isWon: Bool { guesses.last == answer }
    var isOver: Bool { isWon || guesses.count >= Self.maxGuesses }
    var isFinished: Bool { isOver }
    var hasStarted: Bool { !guesses.isEmpty }

    // MARK: - Setup

    init(difficulty: PuzzleDifficulty, seed: UInt64, words: WordList = .bundled) {
        var rng = SeededGenerator(seed: seed)
        let pool = words.answers[Self.length(difficulty)] ?? []
        self.init(difficulty: difficulty, answer: pool.randomElement(using: &rng) ?? "word")
    }

    /// A game with a chosen hidden word (for tests).
    init(difficulty: PuzzleDifficulty = .medium, answer: String) {
        self.difficulty = difficulty
        self.answer = answer.lowercased()
    }

    // MARK: - Marks

    /// Marks each letter of `guess` against `answer`. A letter is only marked
    /// as many times as the answer holds it, right spots first.
    static func marks(_ guess: String, answer: String) -> [Mark] {
        let g = Array(guess), a = Array(answer)
        var marks = [Mark](repeating: .absent, count: g.count)
        var unmatched: [Character: Int] = [:]
        for i in g.indices {
            if i < a.count, g[i] == a[i] {
                marks[i] = .correct
            } else if i < a.count {
                unmatched[a[i], default: 0] += 1
            }
        }
        for i in g.indices where marks[i] != .correct {
            if let n = unmatched[g[i]], n > 0 {
                marks[i] = .present
                unmatched[g[i]] = n - 1
            }
        }
        return marks
    }

    /// Each guess's marks, in order.
    var rows: [[Mark]] { guesses.map { Self.marks($0, answer: answer) } }

    /// The most each letter has been shown to be, for coloring the keyboard.
    var keyMarks: [Character: Mark] {
        var best: [Character: Mark] = [:]
        for guess in guesses {
            for (ch, mark) in zip(guess, Self.marks(guess, answer: answer)) {
                best[ch] = max(best[ch] ?? .absent, mark)
            }
        }
        return best
    }

    // MARK: - Typing

    mutating func type(_ letter: Character) {
        guard !isOver, current.count < length, let l = letter.lowercased().first, ("a"..."z").contains(l) else { return }
        current.append(l)
    }

    mutating func deleteLetter() {
        guard !isOver, !current.isEmpty else { return }
        current.removeLast()
    }

    /// Enters the typed guess if it's a whole, real word.
    @discardableResult
    mutating func submit(words: WordList = .bundled) -> Submission {
        guard !isOver else { return .tooShort }
        guard current.count == length else { return .tooShort }
        guard current == answer || words.isWord(current) else { return .notAWord }
        guesses.append(current)
        current = ""
        return .accepted
    }
}

import Foundation
import Testing
@testable import MiloMinigames

struct WordGuessTests {
    typealias Engine = WordGuessEngine
    typealias Mark = Engine.Mark

    static let words = WordList(answers: ["crane", "apple", "bake", "silver"],
                                allowed: ["slate", "spoon", "eerie", "geese", "trace", "papal", "alley", "level"])

    static func marks(_ s: String) -> [Mark] {
        s.map { $0 == "g" ? .correct : $0 == "y" ? .present : .absent }
    }

    static func play(_ e: inout Engine, _ guess: String) -> Engine.Submission {
        for ch in guess { e.type(ch) }
        return e.submit(words: words)
    }

    @Test func marksRightSpotsWrongSpotsAndMisses() {
        #expect(Engine.marks("slate", answer: "crane") == Self.marks("..g.g"))
        #expect(Engine.marks("trace", answer: "crane") == Self.marks(".ggyg"))
        #expect(Engine.marks("crane", answer: "crane") == Self.marks("ggggg"))
    }

    @Test func repeatedLettersOnlyCountAsOftenAsTheWordHasThem() {
        // One E in the answer: only one guessed E lights up.
        #expect(Engine.marks("geese", answer: "crane") == Self.marks("....g"))
        #expect(Engine.marks("eerie", answer: "crane") == Self.marks("..y.g"))
        // Right spots are counted first: the middle P takes one P, the first P the other.
        #expect(Engine.marks("papal", answer: "apple") == Self.marks("yyg.y"))
        #expect(Engine.marks("alley", answer: "apple") == Self.marks("gy.y."))
        #expect(Engine.marks("level", answer: "apple") == Self.marks("yy..."))
    }

    @Test func theWordHasTheChosenLength() {
        #expect(Engine(length: 4, seed: 3, words: Self.words).answer == "bake")
        #expect(Engine(length: 5, seed: 3, words: Self.words).answer.count == 5)
        #expect(Engine(length: 6, seed: 3, words: Self.words).answer == "silver")
    }

    @Test func onlyWholeRealWordsAreAccepted() {
        var e = Engine(answer: "crane")
        #expect(Self.play(&e, "sla") == .tooShort)
        #expect(e.current == "sla")
        e.deleteLetter(); e.deleteLetter(); e.deleteLetter()
        #expect(Self.play(&e, "qzxvw") == .notAWord)
        #expect(e.guesses.isEmpty)
        for _ in 0..<5 { e.deleteLetter() }
        #expect(Self.play(&e, "slate") == .accepted)
        #expect(e.guesses == ["slate"] && e.current.isEmpty)
    }

    @Test func typingStopsAtTheWordLength() {
        var e = Engine(answer: "crane")
        for ch in "slatey" { e.type(ch) }
        #expect(e.current == "slate")
        e.type("1")
        #expect(e.current == "slate")
    }

    @Test func guessingTheWordWins() {
        var e = Engine(answer: "crane")
        _ = Self.play(&e, "slate")
        _ = Self.play(&e, "crane")
        #expect(e.isWon && e.isOver)
        e.type("a")
        #expect(e.current.isEmpty)
    }

    @Test func sixMissesLose() {
        var e = Engine(answer: "crane")
        for _ in 0..<Engine.maxGuesses { _ = Self.play(&e, "slate") }
        #expect(e.isOver && !e.isWon)
        #expect(Self.play(&e, "spoon") == .tooShort)
        #expect(e.guesses.count == Engine.maxGuesses)
    }

    @Test func keysShowTheBestMarkSoFar() {
        var e = Engine(answer: "crane")
        _ = Self.play(&e, "trace")   // a and e right spot, c wrong spot
        _ = Self.play(&e, "slate")   // a and e again, s/l/t gone
        let keys = e.keyMarks
        #expect(keys["a"] == .correct && keys["c"] == .present && keys["t"] == .absent && keys["s"] == .absent)
        #expect(keys["n"] == nil)
    }

    @Test func statsTrackWinRuns() {
        var s = WordGuessStats()
        s.record(wonIn: 3); s.record(wonIn: 4); s.record(wonIn: nil); s.record(wonIn: 3)
        #expect(s.played == 4 && s.won == 3 && s.winPercent == 75)
        #expect(s.winRun == 1 && s.longestWinRun == 2)
        #expect(s.wins(in: 3) == 2 && s.wins(in: 4) == 1 && s.wins(in: 1) == 0)
    }

    @Test func statsAreKeptPerLengthAndOldOnesStillCount() throws {
        let defaults = try #require(UserDefaults(suiteName: "WordGuessTests.\(UUID())"))
        let store = WordGuessStatsStore(defaults: defaults)
        defaults.set(Data(#"{"played":5,"won":4,"winRun":2,"longestWinRun":3}"#.utf8), forKey: "wordGuess.stats.easy")
        store.record(wonIn: 2, 4)
        store.record(wonIn: nil, 6)
        #expect(store.stats(4).played == 6 && store.stats(4).winRun == 3 && store.stats(4).wins(in: 2) == 1)
        #expect(store.stats(6).played == 1 && store.stats(6).winRun == 0)
        #expect(store.stats(5).played == 0)
    }

    @Test func resumesMidGuess() throws {
        var e = Engine(answer: "crane")
        _ = Self.play(&e, "slate")
        e.type("c")
        let restored = try JSONDecoder().decode(Engine.self, from: JSONEncoder().encode(e))
        #expect(restored == e)
    }

    @Test func bundledListsAreSound() {
        let words = WordList.bundled
        for n in 4...6 {
            let answers = words.answers[n] ?? []
            #expect(answers.count > 400)
            #expect(answers.allSatisfy { words.isWord($0) && $0.allSatisfy { ("a"..."z").contains($0) } })
        }
        #expect(words.isWord("traps") && words.isWord("walked") && words.isWord("tries"))
        #expect(!words.isWord("qzxvw"))
    }
}

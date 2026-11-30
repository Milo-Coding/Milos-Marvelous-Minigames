// Builds Word Guess's word lists.
// Usage: swift tools/make_word_lists.swift
//
// Answers: MiloMinigames/Games/WordGuess/WordGuessAnswers.txt is hand-picked
// common words. This tidies it (lowercase, 4–6 letters, sorted, no repeats,
// one word a line).
//
// Allowed guesses: every 4–6 letter word in Webster's Second International
// (/usr/share/dict/web2 on macOS, public domain: its 1934 copyright has
// lapsed), plus the -s/-es/-ies/-ed/-ing forms of its words, which that
// dictionary leaves out, plus every answer. The forms are made by rule, so a
// few non-words get in; that only makes the game a little more forgiving.
import Foundation

let lengths = 4...6
let dir = "MiloMinigames/Games/WordGuess"
let answersPath = "\(dir)/WordGuessAnswers.txt"
let allowedPath = "\(dir)/WordGuessAllowed.txt"

func words(_ text: String) -> [String] {
    text.split(whereSeparator: \.isWhitespace).map { $0.lowercased() }
}

func isPlain(_ w: String) -> Bool { w.allSatisfy { ("a"..."z").contains($0) } }

let dictionary = try String(contentsOfFile: "/usr/share/dict/web2", encoding: .utf8)
    .split(separator: "\n").map(String.init).filter { isPlain($0) }   // lowercase only: no proper nouns

let vowels = Set("aeiou")

/// The usual endings of a word.
func forms(_ w: String) -> [String] {
    var out: [String] = []
    let last = w.last!, beforeLast = w.dropLast().last
    if ["s", "x", "z", "o"].contains(last) || w.hasSuffix("ch") || w.hasSuffix("sh") {
        out.append(w + "es")
    } else if last == "y", let b = beforeLast, !vowels.contains(b) {
        out.append(w.dropLast() + "ies")
        out.append(w.dropLast() + "ied")
    } else {
        out.append(w + "s")
    }
    if last == "e" {
        out.append(w + "d")
        out.append(w.dropLast() + "ing")
    } else if last != "y" || beforeLast.map(vowels.contains) == true {
        out.append(w + "ed")
        out.append(w + "ing")
    }
    if last == "y" { out.append(w + "ing") }
    return out
}

var allowed = Set<String>()
for w in dictionary where w.count >= 3 {
    if lengths.contains(w.count) { allowed.insert(w) }
    for f in forms(w) where lengths.contains(f.count) { allowed.insert(f) }
}

let rawAnswers = words(try String(contentsOfFile: answersPath, encoding: .utf8))
let answers = Array(Set(rawAnswers.filter { isPlain($0) && lengths.contains($0.count) })).sorted()
let dropped = rawAnswers.filter { !(isPlain($0) && lengths.contains($0.count)) }
let notInDictionary = answers.filter { !allowed.contains($0) }
allowed.formUnion(answers)

try (answers.joined(separator: "\n") + "\n").write(toFile: answersPath, atomically: true, encoding: .utf8)
try (allowed.sorted().joined(separator: "\n") + "\n").write(toFile: allowedPath, atomically: true, encoding: .utf8)

for n in lengths {
    print("\(n) letters: \(answers.filter { $0.count == n }.count) answers, \(allowed.filter { $0.count == n }.count) allowed")
}
if !dropped.isEmpty { print("Dropped (wrong length): \(dropped.joined(separator: " "))") }
if !notInDictionary.isEmpty { print("Answers not in the dictionary (added): \(notInDictionary.joined(separator: " "))") }

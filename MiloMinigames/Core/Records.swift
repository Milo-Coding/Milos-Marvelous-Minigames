import Foundation

/// Wins, losses and draws against the computer on one AI Level.
struct WinRecord: Codable, Equatable, Sendable {
    enum Outcome: Sendable { case won, lost, drawn }

    var won = 0
    var lost = 0
    var drawn = 0

    var played: Int { won + lost + drawn }

    /// "3 won · 5 lost", plus draws once there are any.
    var text: String { "\(won) won · \(lost) lost" + (drawn > 0 ? " · \(drawn) drawn" : "") }

    mutating func add(_ outcome: Outcome) {
        switch outcome {
        case .won: won += 1
        case .lost: lost += 1
        case .drawn: drawn += 1
        }
    }
}

/// Where the two-player board games keep their records, one per AI Level.
struct RecordStore {
    let defaults: UserDefaults

    static var shared: RecordStore { RecordStore(defaults: .standard) }

    private func key(_ gameID: String, _ level: AILevel) -> String { "\(gameID).record.\(level.rawValue)" }

    func record(for gameID: String, _ level: AILevel) -> WinRecord {
        defaults.data(forKey: key(gameID, level)).flatMap { try? JSONDecoder().decode(WinRecord.self, from: $0) } ?? WinRecord()
    }

    func add(_ outcome: WinRecord.Outcome, for gameID: String, _ level: AILevel) {
        var r = record(for: gameID, level)
        r.add(outcome)
        if let data = try? JSONEncoder().encode(r) { defaults.set(data, forKey: key(gameID, level)) }
    }
}

import Foundation

/// One JSON save slot per game, keyed by the game's descriptor id, stored in
/// Application Support. Saves are small, so games write after every move.
struct SaveStore: Sendable {
    let directory: URL

    static let shared = SaveStore(
        directory: URL.applicationSupportDirectory.appending(path: "Saves", directoryHint: .isDirectory)
    )

    private func url(for gameID: String) -> URL {
        directory.appending(path: "\(gameID).json")
    }

    func save<T: Encodable>(_ value: T, for gameID: String) {
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try JSONEncoder().encode(value).write(to: url(for: gameID), options: .atomic)
        } catch {
            assertionFailure("Save failed for \(gameID): \(error)")
        }
    }

    /// Returns nil when there's no save or it can't be decoded (e.g. the
    /// format changed); an unreadable save is removed.
    func load<T: Decodable>(_ type: T.Type, for gameID: String) -> T? {
        guard let data = try? Data(contentsOf: url(for: gameID)) else { return nil }
        if let value = try? JSONDecoder().decode(type, from: data) { return value }
        delete(gameID)
        return nil
    }

    func hasSave(for gameID: String) -> Bool {
        FileManager.default.fileExists(atPath: url(for: gameID).path)
    }

    func delete(_ gameID: String) {
        try? FileManager.default.removeItem(at: url(for: gameID))
    }
}

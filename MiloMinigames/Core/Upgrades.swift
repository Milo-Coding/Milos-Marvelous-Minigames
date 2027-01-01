import Foundation
import Observation

/// One permanent upgrade in Rolling Fort, Bow Rider or Ice Survive. Each game
/// sets its own list, costs and power.
struct PermanentUpgrade: Identifiable, Sendable {
    let id: String
    let title: String
    let iconSystemName: String
    /// What each level costs, cheapest first. Its length is the cap.
    let costs: [Int]
    /// What the upgrade does at a level, e.g. "+20% damage".
    let effect: @Sendable (_ level: Int) -> String

    var maxLevel: Int { costs.count }
}

/// The currency and permanent upgrades one game has built up across runs.
struct UpgradeProgress: Codable, Equatable, Sendable {
    private(set) var balance = 0
    private(set) var levels: [String: Int] = [:]
    /// What was paid for the upgrades owned, so a refund stays exact even if
    /// costs are retuned later.
    private(set) var spent = 0

    func level(_ id: String) -> Int { levels[id] ?? 0 }

    /// The next level's cost, or nil at the cap.
    func nextCost(_ u: PermanentUpgrade) -> Int? {
        level(u.id) < u.maxLevel ? u.costs[level(u.id)] : nil
    }

    func canBuy(_ u: PermanentUpgrade) -> Bool { nextCost(u).map { $0 <= balance } ?? false }

    mutating func earn(_ amount: Int) { balance += max(0, amount) }

    @discardableResult
    mutating func buy(_ u: PermanentUpgrade) -> Bool {
        guard let cost = nextCost(u), cost <= balance else { return false }
        balance -= cost
        spent += cost
        levels[u.id, default: 0] += 1
        return true
    }

    /// Gives back everything spent, for free.
    mutating func refundAll() {
        balance += spent
        spent = 0
        levels = [:]
    }
}

/// Keeps each game's `UpgradeProgress`, apart from its Save.
struct UpgradeStore {
    let defaults: UserDefaults
    static var shared: UpgradeStore { UpgradeStore(defaults: .standard) }

    private func key(_ gameID: String) -> String { "\(gameID).upgrades" }

    func progress(for gameID: String) -> UpgradeProgress {
        defaults.data(forKey: key(gameID)).flatMap { try? JSONDecoder().decode(UpgradeProgress.self, from: $0) } ?? UpgradeProgress()
    }

    @discardableResult
    func update(_ gameID: String, _ change: (inout UpgradeProgress) -> Void) -> UpgradeProgress {
        var p = progress(for: gameID)
        change(&p)
        if let data = try? JSONEncoder().encode(p) { defaults.set(data, forKey: key(gameID)) }
        return p
    }
}

/// One game's permanent upgrades on screen: what's owned, and buying more.
@MainActor
@Observable
final class UpgradeShop {
    let gameID: String
    let upgrades: [PermanentUpgrade]
    private let store: UpgradeStore
    private(set) var progress: UpgradeProgress

    init(gameID: String, upgrades: [PermanentUpgrade], store: UpgradeStore = .shared) {
        self.gameID = gameID
        self.upgrades = upgrades
        self.store = store
        progress = store.progress(for: gameID)
    }

    func earn(_ amount: Int) { progress = store.update(gameID) { $0.earn(amount) } }
    func buy(_ u: PermanentUpgrade) { progress = store.update(gameID) { $0.buy(u) } }
    func refundAll() { progress = store.update(gameID) { $0.refundAll() } }
}

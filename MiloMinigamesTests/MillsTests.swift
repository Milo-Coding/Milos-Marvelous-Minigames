import Foundation
import Testing
@testable import MiloMinigames

struct MillsTests {
    typealias Engine = MillsEngine
    typealias Move = MillsEngine.Move

    private func board(_ pieces: [Int: Int]) -> [Int?] {
        (0..<24).map { pieces[$0] }
    }

    @Test func geometryIsConsistent() {
        #expect(Engine.mills.count == 16)
        #expect(Engine.millsThrough.allSatisfy { $0.count == 2 })
        // Corners have 2 neighbors, edge midpoints 3 or 4.
        #expect(Engine.neighbors[0] == [1, 9])
        #expect(Engine.neighbors[4] == [1, 3, 5, 7])
        #expect(Engine.neighbors.allSatisfy { (2...4).contains($0.count) })
    }

    @Test func placingThenMovingPhase() throws {
        var e = Engine()
        #expect(e.legalMoves().count == 24)
        try e.apply(Move(to: 0))
        #expect(e.inHand == [8, 9])
        #expect(e.currentPlayer == 1)
        #expect(throws: Engine.MoveError.illegal) { try e.apply(Move(to: 0)) }
        #expect(throws: Engine.MoveError.illegal) { try e.apply(Move(from: 0, to: 1)) }
    }

    @Test func formingAMillRequiresARemoval() throws {
        var e = Engine(points: board([0: 0, 1: 0, 9: 1, 10: 1]), inHand: [5, 5], currentPlayer: 0)
        #expect(e.formsMill(from: nil, to: 2, seat: 0))
        #expect(throws: Engine.MoveError.illegal) { try e.apply(Move(to: 2)) }
        let removals = e.legalMoves().filter { $0.to == 2 }.compactMap(\.remove)
        #expect(Set(removals) == [9, 10])
        try e.apply(Move(to: 2, remove: 9))
        #expect(e.points[9] == nil)
        #expect(e.points[2] == 0)
    }

    @Test func piecesInAMillAreSafeUnlessAllAre() {
        // Seat 1 has a mill on 21-22-23 and a loose piece on 9.
        let e = Engine(points: board([21: 1, 22: 1, 23: 1, 9: 1]), inHand: [0, 0], currentPlayer: 0)
        #expect(e.removable(by: 0) == [9])
        let all = Engine(points: board([21: 1, 22: 1, 23: 1]), inHand: [0, 0], currentPlayer: 0)
        #expect(all.removable(by: 0) == [21, 22, 23])
    }

    @Test func movingStepsAlongLinesAndFliesAtThree() {
        let four = Engine(points: board([0: 0, 4: 0, 13: 0, 23: 0, 9: 1, 10: 1, 11: 1, 20: 1]), inHand: [0, 0], currentPlayer: 0)
        #expect(Set(four.destinations(from: 0, seat: 0)) == [1])
        let three = Engine(points: board([0: 0, 4: 0, 13: 0, 9: 1, 10: 1, 11: 1, 20: 1]), inHand: [0, 0], currentPlayer: 0)
        #expect(three.canFly(0))
        #expect(three.destinations(from: 0, seat: 0).count == 24 - 7)
    }

    @Test func downToTwoPiecesLoses() throws {
        // Seat 0 has 3 pieces, so it flies 5 -> 2 to close 0-1-2.
        var e = Engine(points: board([0: 0, 1: 0, 5: 0, 9: 1, 10: 1, 16: 1]), inHand: [0, 0], currentPlayer: 0)
        try e.apply(Move(from: 5, to: 2, remove: 16))
        #expect(e.winner == 0)
        #expect(e.isFinished)
    }

    @Test func noLegalMoveLoses() throws {
        // Seat 1 (0, 2, 6, 23) is hemmed in except for 0 -> 9; seat 0 fills 9.
        var e = Engine(points: board([0: 1, 2: 1, 6: 1, 23: 1,
                                      1: 0, 14: 0, 21: 0, 22: 0, 7: 0, 11: 0, 10: 0, 3: 0, 4: 0]),
                       inHand: [0, 0], currentPlayer: 0)
        #expect(!e.formsMill(from: 10, to: 9, seat: 0))
        try e.apply(Move(from: 10, to: 9))
        #expect(e.plainMoves(for: 1).isEmpty)
        #expect(e.winner == 0)
    }

    @Test func quietGamesEndInADraw() throws {
        // Both sides shuffle one piece back and forth without forming a mill.
        var e = Engine(points: board([0: 0, 8: 0, 12: 0, 17: 0, 23: 1, 18: 1, 15: 1, 16: 1]), inHand: [0, 0], currentPlayer: 0)
        var out = true
        while !e.isFinished {
            let m = e.currentPlayer == 0
                ? (out ? Move(from: 0, to: 1) : Move(from: 1, to: 0))
                : (out ? Move(from: 23, to: 22) : Move(from: 22, to: 23))
            try e.apply(m)
            if e.currentPlayer == 0 { out.toggle() }
        }
        #expect(e.isDraw)
        #expect(e.moveCount == Engine.quietMoveLimit)
    }

    /// Seat 0 (0, 1, 5) is flying; seat 1 has 4. Flying 5 -> 2 closes 0-1-2.
    private func fourAgainstThree() -> Engine {
        Engine(points: board([0: 0, 1: 0, 5: 0, 9: 1, 13: 1, 20: 1, 22: 1]), inHand: [0, 0], currentPlayer: 0)
    }

    @Test func threeAgainstThreeOffersADraw() throws {
        var e = fourAgainstThree()
        try e.apply(Move(from: 5, to: 2, remove: 9))
        #expect(e.isDrawOffered)
        #expect(!e.isFinished)
        #expect(e.legalMoves().isEmpty)
        #expect(throws: Engine.MoveError.drawOffered) { try e.apply(Move(from: 13, to: 3)) }
    }

    @Test func acceptingTheOfferIsADraw() throws {
        var e = fourAgainstThree()
        try e.apply(Move(from: 5, to: 2, remove: 9))
        e.answerDrawOffer(accept: true)
        #expect(e.isDraw)
        #expect(e.isFinished)
        #expect(e.winner == nil)
    }

    @Test func decliningPlaysOnWithoutAnotherOffer() throws {
        var e = fourAgainstThree()
        try e.apply(Move(from: 5, to: 2, remove: 9))
        e.answerDrawOffer(accept: false)
        #expect(!e.isDrawOffered)
        #expect(e.currentPlayer == 1)
        try e.apply(Move(from: 13, to: 3))
        try e.apply(Move(from: 2, to: 5))
        #expect(!e.isDrawOffered)
        #expect(!e.isFinished)
        #expect(!e.legalMoves().isEmpty)
    }

    @Test func threeOnBoardWhilePlacingIsNoOffer() throws {
        var e = Engine(points: board([0: 0, 1: 0, 9: 1, 13: 1, 20: 1, 22: 1]), inHand: [1, 2], currentPlayer: 0)
        try e.apply(Move(to: 2, remove: 9))
        #expect(e.onBoard(0) == 3 && e.onBoard(1) == 3)
        #expect(!e.isDrawOffered)
        #expect(!e.legalMoves().isEmpty)
    }

    @Test func oldSavesAtThreeAgainstThreeGetNoOffer() throws {
        // A save from before the offer existed has no drawOffer key.
        var e = fourAgainstThree()
        try e.apply(Move(from: 5, to: 2, remove: 9))
        e.answerDrawOffer(accept: false)
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(e)) as? [String: Any])
        json["drawOffer"] = nil
        var old = try JSONDecoder().decode(Engine.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(!old.isDrawOffered)
        try old.apply(Move(from: 13, to: 3))
        #expect(!old.isDrawOffered)
    }

    @Test func aiScoresAnOfferAsADraw() throws {
        var e = fourAgainstThree()
        try e.apply(Move(from: 5, to: 2, remove: 9))
        var search = MillsAI.Search(limit: .max)
        #expect(search.negamax(e, depth: 3, alpha: -Int.max, beta: Int.max) == 0)
    }

    @Test(arguments: [AILevel.easy, .medium, .hard])
    func aiAlwaysPlaysLegalMoves(level: AILevel) throws {
        var e = Engine()
        var turns = 0
        while !e.isFinished && turns < 30 {
            if e.isDrawOffered { e.answerDrawOffer(accept: false) }
            let m = MillsAI.move(in: e, level: level, seed: UInt64(turns))
            #expect(e.legalMoves().contains(m))
            try e.apply(m)
            turns += 1
        }
    }

    @Test func mediumTakesAMill() {
        let e = Engine(points: board([0: 0, 1: 0, 9: 1, 10: 1]), inHand: [5, 5], currentPlayer: 0)
        #expect(MillsAI.move(in: e, level: .medium, seed: 1).to == 2)
    }

    @Test func hardBeatsEasy() throws {
        var hardWins = 0
        for seed in UInt64(0)..<2 {
            var e = Engine()
            while !e.isFinished {
                if e.isDrawOffered { e.answerDrawOffer(accept: false); continue }
                let level: AILevel = e.currentPlayer == 0 ? .easy : .hard
                try e.apply(MillsAI.move(in: e, level: level, seed: seed &+ UInt64(e.moveCount)))
            }
            if e.winner == 1 { hardWins += 1 }
        }
        #expect(hardWins == 2)
    }
}

@MainActor
struct MillsDrawOfferSessionTests {
    private func session(_ store: SaveStore) -> TwoPlayerSession<MillsEngine> {
        TwoPlayerSession(gameID: MillsView.gameID, store: store, aiDelay: .zero) { e, level, seed in
            MillsAI.move(in: e, level: level, seed: seed)
        }
    }

    private func fourAgainstThree() -> MillsEngine {
        MillsEngine(points: (0..<24).map { [0: 0, 1: 0, 5: 0, 9: 1, 13: 1, 20: 1, 22: 1][$0] }, inHand: [0, 0], currentPlayer: 0)
    }

    @Test func offerPausesPlaySavesAndResumes() throws {
        let store = SaveStore(directory: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString))
        let s = session(store)
        s.newGame(fourAgainstThree(), opponent: .friend, firstMove: .first, player1Seat: 0)
        #expect(s.play(.init(from: 5, to: 2, remove: 9)))
        let offered = try #require(s.engine)
        #expect(offered.isDrawOffered)
        #expect(!s.canHumanMove)

        let reopened = session(store)
        reopened.loadSave()
        reopened.resumeSave()
        #expect(reopened.engine == offered)
        reopened.update { $0.answerDrawOffer(accept: true) }
        #expect(reopened.resultTitle == "It's a Draw")
        #expect(!store.hasSave(for: MillsView.gameID))
    }

    @Test func computerWaitsForTheAnswerThenPlays() async throws {
        let store = SaveStore(directory: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString))
        let s = session(store)
        s.newGame(fourAgainstThree(), opponent: .computer(.easy), firstMove: .first, player1Seat: 0)
        #expect(s.play(.init(from: 5, to: 2, remove: 9)))
        #expect(!s.isComputerTurn)
        await s.waitForComputer()
        #expect(s.engine?.moveCount == 1)
        s.update { $0.answerDrawOffer(accept: false) }
        await s.waitForComputer()
        #expect(s.engine?.moveCount == 2)
    }
}

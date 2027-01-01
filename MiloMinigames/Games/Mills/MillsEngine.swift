import Foundation

/// Mills (Nine Men's Morris). Each side places 9 pieces, then moves them
/// along the lines to a neighboring point. Three in a line is a Mill, and
/// forming one removes an enemy piece (not one in a Mill, unless every enemy
/// piece is in one). A side down to 3 pieces may fly to any empty point. A
/// side left with 2 pieces, or with no legal move, loses. When both sides
/// are down to 3 (every piece placed), a draw is offered once; declining it
/// plays on.
///
/// Points are numbered 0...23, outer square first, top to bottom, left to
/// right. Seat 0 moves first. A move is one whole turn: the placement or
/// step, plus the piece it removes if it formed a Mill.
struct MillsEngine: TwoPlayerEngine {
    typealias PlayerID = Int

    static let piecesPerSide = 9
    /// A draw once this many moves in a row pass without a removal, after
    /// every piece is placed, so games can't go on forever.
    static let quietMoveLimit = 100

    struct Move: Codable, Hashable, Sendable {
        /// nil while placing.
        var from: Int?
        var to: Int
        /// The enemy piece removed, when the move forms a Mill.
        var remove: Int?
    }

    enum MoveError: Error, Equatable {
        case gameFinished, illegal, drawOffered
    }

    /// The one-time draw offer when both sides are down to 3 pieces.
    enum DrawOffer: String, Codable, Sendable {
        /// Waiting on an answer; no move can be played.
        case pending
        case accepted, declined
    }

    /// The 16 lines of three.
    static let mills: [[Int]] = [
        [0, 1, 2], [3, 4, 5], [6, 7, 8], [9, 10, 11], [12, 13, 14], [15, 16, 17], [18, 19, 20], [21, 22, 23],
        [0, 9, 21], [3, 10, 18], [6, 11, 15], [1, 4, 7], [16, 19, 22], [8, 12, 17], [5, 13, 20], [2, 14, 23],
    ]

    /// Where each point sits on a 7x7 grid, as (column, row).
    static let coordinates: [(x: Int, y: Int)] = [
        (0, 0), (3, 0), (6, 0), (1, 1), (3, 1), (5, 1), (2, 2), (3, 2), (4, 2),
        (0, 3), (1, 3), (2, 3), (4, 3), (5, 3), (6, 3),
        (2, 4), (3, 4), (4, 4), (1, 5), (3, 5), (5, 5), (0, 6), (3, 6), (6, 6),
    ]

    /// Points joined by a line segment.
    static let neighbors: [[Int]] = {
        var result = [[Int]](repeating: [], count: 24)
        for line in mills {
            for (a, b) in [(line[0], line[1]), (line[1], line[2])] {
                result[a].append(b)
                result[b].append(a)
            }
        }
        return result.map { $0.sorted() }
    }()

    /// The Mills each point belongs to (always two).
    static let millsThrough: [[[Int]]] = (0..<24).map { p in mills.filter { $0.contains(p) } }

    /// Which seat has a piece on each point (nil = empty).
    private(set) var points: [Int?] = Array(repeating: nil, count: 24)
    /// Pieces each seat has yet to place.
    private(set) var inHand = [piecesPerSide, piecesPerSide]
    private(set) var currentPlayer = 0
    private(set) var lastMove: Move?
    private(set) var winner: Int?
    private(set) var quietMoves = 0
    private(set) var moveCount = 0
    /// nil until both sides reach 3 pieces (and in saves from before the offer existed).
    private(set) var drawOffer: DrawOffer?

    init() {}

    /// A position for tests.
    init(points: [Int?], inHand: [Int], currentPlayer: Int) {
        self.points = points
        self.inHand = inHand
        self.currentPlayer = currentPlayer
    }

    var hasStarted: Bool { moveCount > 0 }
    var isDraw: Bool { winner == nil && (quietMoves >= Self.quietMoveLimit || drawOffer == .accepted) }
    var isFinished: Bool { winner != nil || isDraw }
    var isDrawOffered: Bool { drawOffer == .pending }
    var isAwaitingDecision: Bool { isDrawOffered }
    func moveSound(from old: Self) -> Sound { lastMove?.remove == nil ? .bump : .pop(4) }

    /// Every piece is placed and both sides have exactly 3 left.
    var isThreeAgainstThree: Bool { inHand == [0, 0] && onBoard(0) == 3 && onBoard(1) == 3 }

    /// Settles a pending draw offer: accepting ends the game as a draw,
    /// declining plays on with no further offer.
    mutating func answerDrawOffer(accept: Bool) {
        guard isDrawOffered else { return }
        drawOffer = accept ? .accepted : .declined
    }

    func onBoard(_ seat: Int) -> Int { points.count { $0 == seat } }
    func isPlacing(_ seat: Int) -> Bool { inHand[seat] > 0 }
    func canFly(_ seat: Int) -> Bool { !isPlacing(seat) && onBoard(seat) == 3 }

    /// Whether `point` is part of a Mill of its owner's pieces.
    func isInMill(_ point: Int) -> Bool {
        guard let seat = points[point] else { return false }
        return Self.millsThrough[point].contains { $0.allSatisfy { points[$0] == seat } }
    }

    /// Whether moving `seat`'s piece from `from` (nil = placing) to `to`
    /// would form a Mill.
    func formsMill(from: Int?, to: Int, seat: Int) -> Bool {
        Self.millsThrough[to].contains { line in
            line.allSatisfy { $0 == to || ($0 != from && points[$0] == seat) }
        }
    }

    /// Enemy pieces `seat` may remove: those outside Mills, or any if all
    /// are in Mills.
    func removable(by seat: Int) -> [Int] {
        let enemy = points.indices.filter { points[$0] == 1 - seat }
        let free = enemy.filter { !isInMill($0) }
        return free.isEmpty ? enemy : free
    }

    /// Where the piece on `from` can go (or, with nil, where a piece can be placed).
    func destinations(from: Int?, seat: Int) -> [Int] {
        guard let from else { return points.indices.filter { points[$0] == nil } }
        guard points[from] == seat else { return [] }
        if canFly(seat) { return points.indices.filter { points[$0] == nil } }
        return Self.neighbors[from].filter { points[$0] == nil }
    }

    /// Steps and placements, ignoring removals.
    func plainMoves(for seat: Int) -> [(from: Int?, to: Int)] {
        if isPlacing(seat) { return destinations(from: nil, seat: seat).map { (nil, $0) } }
        return points.indices.filter { points[$0] == seat }.flatMap { f in
            destinations(from: f, seat: seat).map { (f, $0) }
        }
    }

    func legalMoves() -> [Move] {
        guard !isFinished, !isDrawOffered else { return [] }
        let seat = currentPlayer
        return plainMoves(for: seat).flatMap { m -> [Move] in
            guard formsMill(from: m.from, to: m.to, seat: seat) else { return [Move(from: m.from, to: m.to)] }
            var after = self
            after.points[m.to] = seat
            if let f = m.from { after.points[f] = nil }
            let targets = after.removable(by: seat)
            return targets.isEmpty ? [Move(from: m.from, to: m.to)] : targets.map { Move(from: m.from, to: m.to, remove: $0) }
        }
    }

    mutating func apply(_ move: Move) throws {
        guard !isFinished else { throw MoveError.gameFinished }
        guard !isDrawOffered else { throw MoveError.drawOffered }
        let seat = currentPlayer
        guard points[move.to] == nil, destinations(from: move.from, seat: seat).contains(move.to) else {
            throw MoveError.illegal
        }
        if move.from == nil, !isPlacing(seat) { throw MoveError.illegal }
        if move.from != nil, isPlacing(seat) { throw MoveError.illegal }
        let mill = formsMill(from: move.from, to: move.to, seat: seat)

        var next = self
        if let f = move.from { next.points[f] = nil } else { next.inHand[seat] -= 1 }
        next.points[move.to] = seat
        let targets = next.removable(by: seat)
        if mill, !targets.isEmpty {
            guard let r = move.remove, targets.contains(r) else { throw MoveError.illegal }
            next.points[r] = nil
        } else if move.remove != nil {
            throw MoveError.illegal
        }

        next.moveCount += 1
        let everyonePlaced = next.inHand == [0, 0]
        next.quietMoves = (move.remove != nil || !everyonePlaced) ? 0 : next.quietMoves + 1
        next.lastMove = move
        next.currentPlayer = 1 - seat
        let enemy = 1 - seat
        if !next.isPlacing(enemy), next.onBoard(enemy) < 3 {
            next.winner = seat
        } else if next.plainMoves(for: enemy).isEmpty {
            next.winner = seat
        } else if next.drawOffer == nil, next.isThreeAgainstThree, !isThreeAgainstThree {
            next.drawOffer = .pending
        }
        self = next
    }
}

import Foundation
import Observation
import SwiftUI

/// One game on one phone: the position and its history, piece identities for animation,
/// the clocks, the engine opponent, and saving.
@MainActor
@Observable
final class GameModel {
    struct BoardPiece: Identifiable, Equatable {
        let id: Int
        let piece: Piece
        let square: Int
    }

    enum Outcome: Equatable {
        case checkmate(whiteWins: Bool)
        case resignation(whiteWins: Bool)
        case flag(whiteWins: Bool)
        case stalemate, repetition, fiftyMoves, insufficient, agreement, timeoutVsInsufficient

        var whiteWins: Bool? {
            switch self {
            case .checkmate(let w), .resignation(let w), .flag(let w): w
            default: nil
            }
        }

        var result: String { whiteWins.map { $0 ? "1-0" : "0-1" } ?? "1/2-1/2" }

        var reason: String {
            switch self {
            case .checkmate: "Checkmate"
            case .resignation: "Resignation"
            case .flag: "Out of time"
            case .stalemate: "Stalemate"
            case .repetition: "Threefold repetition"
            case .fiftyMoves: "Fifty-move rule"
            case .insufficient: "Insufficient material"
            case .agreement: "Draw agreed"
            case .timeoutVsInsufficient: "Time out, but no mating material"
            }
        }
    }

    private struct Snapshot {
        let position: Position
        let ids: [Int?]
        let whiteTime: Double
        let blackTime: Double
        let lastMove: Move?
    }

    // MARK: State

    private(set) var setup: GameSetup
    private(set) var startFEN: String
    private(set) var position: Position
    private(set) var legal: [Move] = []
    private(set) var sans: [String] = []
    private(set) var uciMoves: [String] = []
    private(set) var lastMove: Move?
    private(set) var outcome: Outcome?
    private(set) var moveCount = 0
    private(set) var thinking = false
    private(set) var paused = false
    /// Hand-off: the phone is closed and on its way to the other player, so both clocks wait.
    private(set) var passing = false
    /// A pawn waiting for its promotion choice.
    private(set) var pendingPromotion: (from: Int, to: Int)?
    /// A move queued while the engine thinks, played as soon as it is legal.
    private(set) var premove: (from: Int, to: Int)?
    var selected: Int?
    var flipped = false

    private(set) var whiteTime: Double
    private(set) var blackTime: Double
    private(set) var clockRunning = false

    private var ids: [Int?] = Array(repeating: nil, count: 64)
    private var nextID = 1
    private var history: [Snapshot] = []
    private var keys: [String] = []
    private var ticker: Task<Void, Never>?
    private var lastTick = Date()
    private var turnSpent: Double = 0
    private var searchToken = 0
    private var recordID = UUID()
    private var recordDate = Date()
    private let persistent: Bool

    // MARK: Setup

    /// A game that is not saved, for previews and snapshots.
    convenience init(fen: String = Position.startFEN) {
        self.init(setup: GameSetup(mode: .twoPlayers), fen: fen, persistent: false)
    }

    init(setup: GameSetup, fen: String = Position.startFEN, persistent: Bool = true) {
        self.setup = setup
        self.persistent = persistent
        startFEN = fen
        position = Position(fen: fen) ?? Position(fen: Position.startFEN)!
        whiteTime = setup.time.seconds
        blackTime = setup.time.seconds
        flipped = setup.mode == .engine && !setup.humanWhite
        assignIDs()
        legal = position.legalMoves()
        keys = [position.repetitionKey]
    }

    /// Restores a saved game. A timed game in progress comes back paused.
    convenience init(record: GameRecord) {
        self.init(setup: record.setup, fen: record.startFEN)
        recordID = record.id
        recordDate = record.date
        for uci in record.moves {
            guard let move = move(fromUCI: uci) else { break }
            apply(move, live: false)
        }
        whiteTime = record.whiteTime
        blackTime = record.blackTime
        flipped = record.flipped
        if outcome == nil, let result = record.result {
            let whiteWins = result == "1-0"
            switch record.termination {
            case "Resignation": outcome = .resignation(whiteWins: whiteWins)
            case "Out of time": outcome = .flag(whiteWins: whiteWins)
            case "Time out, but no mating material": outcome = .timeoutVsInsufficient
            default: outcome = .agreement
            }
        }
        if outcome == nil, !setup.time.untimed, moveCount > 0 { paused = true }
    }

    /// Call once the view is on screen, so an engine that moves first starts thinking.
    func begin() {
        if !paused { scheduleEngine() }
    }

    func stop() {
        stopClock()
        cancelEngine()
    }

    var record: GameRecord {
        GameRecord(id: recordID, date: recordDate, setup: setup, startFEN: startFEN, moves: uciMoves, sans: sans,
                   whiteTime: whiteTime, blackTime: blackTime, flipped: flipped,
                   result: outcome?.result, termination: outcome?.reason, opening: opening?.name)
    }

    /// The most specific named opening the game has reached so far.
    var opening: Openings.Opening? { Openings.opening(alongKeys: keys) }

    // MARK: Board queries

    var pieces: [BoardPiece] {
        (0..<64).compactMap { s in
            guard let p = position.board[s], let id = ids[s] else { return nil }
            return BoardPiece(id: id, piece: p, square: s)
        }
    }

    /// Squares the selected piece can move to; while the engine thinks, its premove squares.
    var targets: [Int] {
        guard let s = selected else { return [] }
        if engineToMove { return Array(Set(premoveOptions.filter { $0.from == s }.map(\.to))) }
        return Array(Set(legal.filter { $0.from == s }.map(\.to)))
    }

    var checkedKing: Int? { position.sideInCheck ? position.king(white: position.whiteToMove) : nil }

    var engineToMove: Bool { setup.isEngine(white: position.whiteToMove) && outcome == nil }

    /// Takebacks are for casual games. Against the engine you take back your own last move.
    var canUndo: Bool {
        guard setup.casual else { return false }
        if setup.mode == .twoPlayers { return !history.isEmpty }
        if setup.mode == .watch { return false }
        return sans.count >= (startsWithHuman ? 1 : 2)
    }

    private var startsWithHuman: Bool { (Position(fen: startFEN)?.whiteToMove ?? true) == setup.humanWhite }

    func name(white: Bool) -> String { setup.name(white: white) }

    func detail(white: Bool) -> String {
        if let opponent = setup.opponent(white: white) {
            return thinking ? "Thinking" : opponent.ratingText
        }
        if outcome != nil { return "Game over" }
        return position.whiteToMove == white ? "To move" : "Waiting"
    }

    func timeText(white: Bool) -> String {
        setup.time.untimed ? "∞" : Self.clock(white ? whiteTime : blackTime)
    }

    var resultTitle: String {
        guard let outcome else { return "" }
        if let w = outcome.whiteWins {
            if setup.mode == .engine { return w == setup.humanWhite ? "You win" : "\(setup.opponent!.name) wins" }
            if setup.mode == .watch { return "\(setup.name(white: w)) wins" }
            return w ? "White wins" : "Black wins"
        }
        return "Draw"
    }

    // MARK: Input

    func tap(_ s: Int) {
        guard outcome == nil, !paused, !passing, pendingPromotion == nil else { return }
        if engineToMove {
            tapDuringEngineTurn(s)
            return
        }
        if let from = selected, legal.contains(where: { $0.from == from && $0.to == s }) {
            play(from: from, to: s)
            return
        }
        if let p = position.board[s], p.white == position.whiteToMove {
            selected = (selected == s) ? nil : s
        } else {
            selected = nil
        }
    }

    func canMove(from: Int, to: Int) -> Bool {
        guard outcome == nil, !paused, !passing else { return false }
        if engineToMove { return premoveOptions.contains { $0.from == from && $0.to == to } }
        return legal.contains { $0.from == from && $0.to == to }
    }

    func canPickUp(_ s: Int) -> Bool {
        guard outcome == nil, !paused, !passing, let p = position.board[s] else { return false }
        if setup.mode == .watch { return false }
        if setup.mode == .engine { return p.white == setup.humanWhite && (!engineToMove || setup.premoves) }
        return p.white == position.whiteToMove
    }

    func play(from: Int, to: Int) {
        if engineToMove {
            premove = (from, to)
            selected = nil
            return
        }
        let candidates = legal.filter { $0.from == from && $0.to == to }
        guard let first = candidates.first else { return }
        if candidates.count > 1 {
            pendingPromotion = (from, to)
            selected = nil
            return
        }
        apply(first)
    }

    func promote(to kind: Piece.Kind) {
        guard let pending = pendingPromotion else { return }
        pendingPromotion = nil
        if let move = legal.first(where: { $0.from == pending.from && $0.to == pending.to && $0.promotion == kind }) {
            apply(move)
        }
    }

    func cancelPromotion() { pendingPromotion = nil }

    // MARK: Premoves

    /// Moves your pieces could make if it were your turn now. Checked again when the turn comes.
    private var premoveOptions: [Move] {
        guard setup.premoves else { return [] }
        var p = position
        p.whiteToMove.toggle()
        p.enPassant = nil
        return p.legalMoves()
    }

    private func tapDuringEngineTurn(_ s: Int) {
        guard setup.premoves else { return }
        if let from = selected, premoveOptions.contains(where: { $0.from == from && $0.to == s }) {
            premove = (from, s)
            selected = nil
            return
        }
        premove = nil
        if let p = position.board[s], p.white == setup.humanWhite {
            selected = (selected == s) ? nil : s
        } else {
            selected = nil
        }
    }

    private func playPremove() {
        guard let pm = premove else { return }
        premove = nil
        let candidates = legal.filter { $0.from == pm.from && $0.to == pm.to }
        guard let move = candidates.first(where: { $0.promotion == nil || $0.promotion == .queen }) else { return }
        withAnimation(.spring(response: 0.34, dampingFraction: 0.82)) { apply(move) }
    }

    // MARK: Moves

    private func move(fromUCI uci: String) -> Move? {
        let chars = Array(uci)
        guard chars.count >= 4,
              let from = Square.parse(Substring(String(chars[0...1]))),
              let to = Square.parse(Substring(String(chars[2...3]))) else { return nil }
        let promo = chars.count > 4 ? Piece.Kind(rawValue: chars[4]) : nil
        return legal.first { $0.from == from && $0.to == to && $0.promotion == promo }
    }

    func play(_ move: Move) { apply(move) }

    private func apply(_ move: Move, live: Bool = true) {
        history.append(Snapshot(position: position, ids: ids, whiteTime: whiteTime, blackTime: blackTime, lastMove: lastMove))
        sans.append(position.san(move))
        uciMoves.append(move.uci)
        moveIDs(for: move)
        let mover = position.whiteToMove
        if live, moveCount > 0, !setup.time.untimed {
            if mover { whiteTime += setup.time.increment } else { blackTime += setup.time.increment }
        }
        position = position.applying(move)
        lastMove = move
        selected = nil
        moveCount += 1
        turnSpent = 0
        legal = position.legalMoves()
        keys.append(position.repetitionKey)
        decideOutcome()
        guard live else { return }
        if outcome != nil {
            finish()
        } else {
            if !setup.time.untimed && !paused { startClock() }
            save()
            scheduleEngine()
        }
    }

    private func decideOutcome() {
        if legal.isEmpty {
            outcome = position.sideInCheck ? .checkmate(whiteWins: !position.whiteToMove) : .stalemate
        } else if position.insufficientMaterial {
            outcome = .insufficient
        } else if keys.filter({ $0 == keys.last }).count >= 3 {
            outcome = .repetition
        } else if position.halfmove >= 100 {
            outcome = .fiftyMoves
        }
    }

    private func finish() {
        stopClock()
        cancelEngine()
        premove = nil
        guard persistent else { return }
        GameStore.saveCurrent(record)
        GameStore.archive(record)
    }

    private func save() {
        if persistent { GameStore.saveCurrent(record) }
    }

    func undo() {
        guard canUndo else { return }
        cancelEngine()
        premove = nil
        pendingPromotion = nil
        repeat { popOne() } while setup.mode == .engine && !history.isEmpty && setup.isEngine(white: position.whiteToMove)
        if history.isEmpty { stopClock() }
        save()
        scheduleEngine()
    }

    private func popOne() {
        guard let last = history.popLast() else { return }
        position = last.position
        ids = last.ids
        whiteTime = last.whiteTime
        blackTime = last.blackTime
        lastMove = last.lastMove
        sans.removeLast()
        uciMoves.removeLast()
        keys.removeLast()
        moveCount -= 1
        selected = nil
        outcome = nil
        turnSpent = 0
        legal = position.legalMoves()
    }

    // MARK: Ending a game early

    /// In a two-player game the side to move resigns; against the engine, you do.
    func resign() {
        guard outcome == nil else { return }
        let resigningWhite = setup.mode == .engine ? setup.humanWhite : position.whiteToMove
        outcome = .resignation(whiteWins: !resigningWhite)
        finish()
    }

    func agreeDraw() {
        guard outcome == nil else { return }
        outcome = .agreement
        finish()
    }

    /// The engine takes a draw when it is not better and the game is past the opening.
    func offerDrawToEngine() -> Bool {
        guard outcome == nil, setup.mode == .engine else { return false }
        let score = ChessEngine.shared.lastScore ?? 0
        let accepts = (moveCount >= 30 && score <= 25) || score <= -150
        if accepts { agreeDraw() }
        return accepts
    }

    // MARK: Pause

    func pause() {
        guard outcome == nil, !paused else { return }
        paused = true
        stopClock()
        cancelEngine()
        save()
    }

    /// Closing the phone in a Hand-off game hands the turn over: the clocks stop until it opens again.
    func beginPass() {
        guard outcome == nil, !paused, !passing, moveCount > 0 else { return }
        passing = true
        stopClock()
        selected = nil
        save()
    }

    func endPass() {
        guard passing else { return }
        passing = false
        if !paused, moveCount > 0, outcome == nil, !setup.time.untimed { startClock() }
    }

    func resume() {
        guard paused else { return }
        paused = false
        if moveCount > 0, outcome == nil, !passing, !setup.time.untimed { startClock() }
        scheduleEngine()
    }

    // MARK: Engine

    private func scheduleEngine() {
        guard let opponent = setup.opponent(white: position.whiteToMove), outcome == nil, !paused else { return }
        searchToken += 1
        let token = searchToken
        thinking = true
        let fen = startFEN, moves = uciMoves
        let clock = setup.time.untimed ? nil : ChessEngine.Clock(
            whiteMS: Int(whiteTime * 1000), blackMS: Int(blackTime * 1000), incrementMS: Int(setup.time.increment * 1000))
        Task { [weak self] in
            let started = Date()
            let uci = await ChessEngine.shared.bestMove(startFEN: fen, moves: moves, opponent: opponent, clock: clock)
            // A short pause before the reply feels less mechanical than an instant answer.
            let spent = Date().timeIntervalSince(started)
            // When two engines play, each move gets time to be watched.
            let least = self?.setup.mode == .watch ? 1.4 : 0.5
            if spent < least { try? await Task.sleep(for: .seconds(least - spent)) }
            guard let self, token == self.searchToken else { return }
            self.thinking = false
            guard let uci, let move = self.move(fromUCI: uci) else { return }
            withAnimation(.spring(response: 0.42, dampingFraction: 0.84)) { self.apply(move) }
            self.playPremove()
        }
    }

    private func cancelEngine() {
        guard thinking else { return }
        searchToken += 1
        thinking = false
        Task { await ChessEngine.shared.cancel() }
    }

    // MARK: Clock

    private func startClock() {
        guard ticker == nil else { return }
        clockRunning = true
        lastTick = Date()
        ticker = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(100))
                self?.tick()
            }
        }
    }

    private func stopClock() {
        ticker?.cancel()
        ticker = nil
        clockRunning = false
    }

    private func tick() {
        let now = Date()
        let elapsed = now.timeIntervalSince(lastTick)
        lastTick = now
        guard outcome == nil, !paused, !passing else { return }
        // With a delay, the first seconds of each turn are free.
        let before = turnSpent
        turnSpent += elapsed
        let delay = setup.time.delay
        let charge = max(0, turnSpent - delay) - max(0, before - delay)
        if position.whiteToMove { whiteTime = max(0, whiteTime - charge) } else { blackTime = max(0, blackTime - charge) }
        if whiteTime == 0 || blackTime == 0 {
            let whiteFlagged = whiteTime == 0
            outcome = position.hasMatingMaterial(white: !whiteFlagged)
                ? .flag(whiteWins: !whiteFlagged) : .timeoutVsInsufficient
            finish()
        }
    }

    // MARK: Material

    private static let startCounts: [Piece.Kind: Int] = [.queen: 1, .rook: 2, .bishop: 2, .knight: 2, .pawn: 8]
    private static let values: [Piece.Kind: Int] = [.queen: 9, .rook: 5, .bishop: 3, .knight: 3, .pawn: 1]

    /// The opponent's pieces that `white` has taken, most valuable first.
    func captured(byWhite white: Bool) -> [Piece] {
        let remaining = position.board.compactMap { $0 }.filter { $0.white != white }
        var result: [Piece] = []
        for kind in [Piece.Kind.queen, .rook, .bishop, .knight, .pawn] {
            let missing = (Self.startCounts[kind] ?? 0) - remaining.filter { $0.kind == kind }.count
            if missing > 0 { result += Array(repeating: Piece(kind: kind, white: !white), count: missing) }
        }
        return result
    }

    /// How many points of material `white`'s side is ahead by (zero if behind or level).
    func advantage(white: Bool) -> Int {
        let material = { (w: Bool) in self.position.board.compactMap { $0 }.filter { $0.white == w }.reduce(0) { $0 + (Self.values[$1.kind] ?? 0) } }
        return max(0, material(white) - material(!white))
    }

    // MARK: Piece identity

    private func assignIDs() {
        ids = Array(repeating: nil, count: 64)
        for s in 0..<64 where position.board[s] != nil {
            ids[s] = nextID
            nextID += 1
        }
    }

    private func moveIDs(for m: Move) {
        if position.isEnPassant(m) { ids[Square.row(m.from) * 8 + Square.file(m.to)] = nil }
        if position.isCastle(m) {
            let kingSide = m.to > m.from
            let rookFrom = kingSide ? m.from + 3 : m.from - 4
            let rookTo = kingSide ? m.from + 1 : m.from - 1
            ids[rookTo] = ids[rookFrom]
            ids[rookFrom] = nil
        }
        ids[m.to] = ids[m.from]
        ids[m.from] = nil
        if m.promotion != nil {
            // A promoted piece is a new piece, so it fades in rather than morphing.
            ids[m.to] = nextID
            nextID += 1
        }
    }

    static func clock(_ seconds: Double) -> String {
        let s = max(0, seconds)
        if s < 20 { return String(format: "%d:%04.1f", Int(s) / 60, s.truncatingRemainder(dividingBy: 60)) }
        let whole = Int(s.rounded(.up))
        if whole >= 3600 { return String(format: "%d:%02d:%02d", whole / 3600, (whole % 3600) / 60, whole % 60) }
        return String(format: "%d:%02d", whole / 60, whole % 60)
    }
}

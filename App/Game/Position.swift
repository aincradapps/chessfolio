import Foundation

/// A chess position with full legal-move generation.
/// Squares are numbered 0...63 from a8 (0) to h1 (63): index = row * 8 + file, row 0 is rank 8.
struct Piece: Equatable, Hashable {
    enum Kind: Character, CaseIterable {
        case pawn = "p", knight = "n", bishop = "b", rook = "r", queen = "q", king = "k"
    }

    let kind: Kind
    let white: Bool

    /// The asset key, such as "wq" for the white queen.
    var key: String { (white ? "w" : "b") + String(kind.rawValue) }

    var letter: String { kind == .pawn ? "" : String(kind.rawValue).uppercased() }
}

struct Move: Equatable, Hashable {
    let from: Int
    let to: Int
    var promotion: Piece.Kind? = nil

    var uci: String { Square.name(from) + Square.name(to) + (promotion.map { String($0.rawValue) } ?? "") }
}

enum Square {
    static func row(_ s: Int) -> Int { s / 8 }
    static func file(_ s: Int) -> Int { s % 8 }
    static func index(_ row: Int, _ file: Int) -> Int? {
        (0..<8).contains(row) && (0..<8).contains(file) ? row * 8 + file : nil
    }
    static func name(_ s: Int) -> String {
        let files = Array("abcdefgh")
        return "\(files[file(s)])\(8 - row(s))"
    }
    static func parse(_ text: Substring) -> Int? {
        let chars = Array(text)
        guard chars.count == 2, let f = Array("abcdefgh").firstIndex(of: chars[0]),
              let rank = Int(String(chars[1])), (1...8).contains(rank) else { return nil }
        return (8 - rank) * 8 + f
    }
}

struct Position: Equatable {
    static let startFEN = "rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1"

    var board: [Piece?] = Array(repeating: nil, count: 64)
    var whiteToMove = true
    var castleWK = false, castleWQ = false, castleBK = false, castleBQ = false
    var enPassant: Int? = nil
    var halfmove = 0
    var fullmove = 1

    init?(fen: String) {
        let parts = fen.split(separator: " ")
        guard let placement = parts.first else { return nil }
        let rows = placement.split(separator: "/")
        guard rows.count == 8 else { return nil }
        for (r, row) in rows.enumerated() {
            var f = 0
            for ch in row {
                if let n = ch.wholeNumberValue { f += n; continue }
                guard f < 8, let kind = Piece.Kind(rawValue: Character(ch.lowercased())) else { return nil }
                board[r * 8 + f] = Piece(kind: kind, white: ch.isUppercase)
                f += 1
            }
        }
        whiteToMove = parts.count < 2 || parts[1] != "b"
        if parts.count > 2 {
            let c = parts[2]
            castleWK = c.contains("K"); castleWQ = c.contains("Q")
            castleBK = c.contains("k"); castleBQ = c.contains("q")
        }
        if parts.count > 3 { enPassant = Square.parse(parts[3]) }
        if parts.count > 4 { halfmove = Int(parts[4]) ?? 0 }
        if parts.count > 5 { fullmove = Int(parts[5]) ?? 1 }
    }

    var fen: String {
        var rows: [String] = []
        for r in 0..<8 {
            var text = "", empty = 0
            for f in 0..<8 {
                if let p = board[r * 8 + f] {
                    if empty > 0 { text += "\(empty)"; empty = 0 }
                    let c = String(p.kind.rawValue)
                    text += p.white ? c.uppercased() : c
                } else { empty += 1 }
            }
            if empty > 0 { text += "\(empty)" }
            rows.append(text)
        }
        var castle = (castleWK ? "K" : "") + (castleWQ ? "Q" : "") + (castleBK ? "k" : "") + (castleBQ ? "q" : "")
        if castle.isEmpty { castle = "-" }
        return "\(rows.joined(separator: "/")) \(whiteToMove ? "w" : "b") \(castle) \(enPassant.map(Square.name) ?? "-") \(halfmove) \(fullmove)"
    }

    // MARK: Attacks

    private static let knightSteps = [(-2, -1), (-2, 1), (-1, -2), (-1, 2), (1, -2), (1, 2), (2, -1), (2, 1)]
    private static let kingSteps = [(-1, -1), (-1, 0), (-1, 1), (0, -1), (0, 1), (1, -1), (1, 0), (1, 1)]
    private static let diagonals = [(-1, -1), (-1, 1), (1, -1), (1, 1)]
    private static let straights = [(-1, 0), (1, 0), (0, -1), (0, 1)]

    /// Is square `s` attacked by the side `byWhite`?
    func isAttacked(_ s: Int, byWhite: Bool) -> Bool {
        let r = Square.row(s), f = Square.file(s)
        // A white pawn attacks upwards (towards row 0), so it sits one row below the target.
        let pawnRow = byWhite ? r + 1 : r - 1
        for df in [-1, 1] {
            if let t = Square.index(pawnRow, f + df), let p = board[t], p.white == byWhite, p.kind == .pawn { return true }
        }
        for (dr, df) in Self.knightSteps {
            if let t = Square.index(r + dr, f + df), let p = board[t], p.white == byWhite, p.kind == .knight { return true }
        }
        for (dr, df) in Self.kingSteps {
            if let t = Square.index(r + dr, f + df), let p = board[t], p.white == byWhite, p.kind == .king { return true }
        }
        for (steps, kinds) in [(Self.diagonals, [Piece.Kind.bishop, .queen]), (Self.straights, [Piece.Kind.rook, .queen])] {
            for (dr, df) in steps {
                var rr = r + dr, ff = f + df
                while let t = Square.index(rr, ff) {
                    if let p = board[t] {
                        if p.white == byWhite && kinds.contains(p.kind) { return true }
                        break
                    }
                    rr += dr; ff += df
                }
            }
        }
        return false
    }

    func king(white: Bool) -> Int? {
        board.firstIndex { $0 == Piece(kind: .king, white: white) }
    }

    func inCheck(white: Bool) -> Bool {
        guard let k = king(white: white) else { return false }
        return isAttacked(k, byWhite: !white)
    }

    var sideInCheck: Bool { inCheck(white: whiteToMove) }

    // MARK: Moves

    private func pseudoMoves() -> [Move] {
        var moves: [Move] = []
        let us = whiteToMove
        for s in 0..<64 {
            guard let p = board[s], p.white == us else { continue }
            let r = Square.row(s), f = Square.file(s)
            switch p.kind {
            case .pawn:
                let dir = us ? -1 : 1
                let startRow = us ? 6 : 1
                let lastRow = us ? 0 : 7
                func add(_ to: Int) {
                    if Square.row(to) == lastRow {
                        for k in [Piece.Kind.queen, .rook, .bishop, .knight] { moves.append(Move(from: s, to: to, promotion: k)) }
                    } else {
                        moves.append(Move(from: s, to: to))
                    }
                }
                if let one = Square.index(r + dir, f), board[one] == nil {
                    add(one)
                    if r == startRow, let two = Square.index(r + 2 * dir, f), board[two] == nil {
                        moves.append(Move(from: s, to: two))
                    }
                }
                for df in [-1, 1] {
                    guard let t = Square.index(r + dir, f + df) else { continue }
                    if let q = board[t], q.white != us { add(t) } else if t == enPassant { moves.append(Move(from: s, to: t)) }
                }
            case .knight, .king:
                for (dr, df) in p.kind == .knight ? Self.knightSteps : Self.kingSteps {
                    if let t = Square.index(r + dr, f + df), board[t]?.white != us { moves.append(Move(from: s, to: t)) }
                }
                if p.kind == .king { moves += castlingMoves(from: s) }
            case .bishop, .rook, .queen:
                let dirs = p.kind == .bishop ? Self.diagonals : p.kind == .rook ? Self.straights : Self.diagonals + Self.straights
                for (dr, df) in dirs {
                    var rr = r + dr, ff = f + df
                    while let t = Square.index(rr, ff) {
                        if let q = board[t] {
                            if q.white != us { moves.append(Move(from: s, to: t)) }
                            break
                        }
                        moves.append(Move(from: s, to: t))
                        rr += dr; ff += df
                    }
                }
            }
        }
        return moves
    }

    private func castlingMoves(from s: Int) -> [Move] {
        let us = whiteToMove
        let home = us ? 60 : 4
        guard s == home, !isAttacked(home, byWhite: !us) else { return [] }
        var moves: [Move] = []
        let rook = Piece(kind: .rook, white: us)
        if us ? castleWK : castleBK, board[home + 1] == nil, board[home + 2] == nil, board[home + 3] == rook,
           !isAttacked(home + 1, byWhite: !us), !isAttacked(home + 2, byWhite: !us) {
            moves.append(Move(from: home, to: home + 2))
        }
        if us ? castleWQ : castleBQ, board[home - 1] == nil, board[home - 2] == nil, board[home - 3] == nil, board[home - 4] == rook,
           !isAttacked(home - 1, byWhite: !us), !isAttacked(home - 2, byWhite: !us) {
            moves.append(Move(from: home, to: home - 2))
        }
        return moves
    }

    func legalMoves() -> [Move] {
        pseudoMoves().filter { !applying($0).inCheck(white: whiteToMove) }
    }

    func isCastle(_ m: Move) -> Bool {
        board[m.from]?.kind == .king && abs(m.to - m.from) == 2
    }

    func isEnPassant(_ m: Move) -> Bool {
        board[m.from]?.kind == .pawn && m.to == enPassant && board[m.to] == nil
    }

    func applying(_ m: Move) -> Position {
        var next = self
        guard let piece = board[m.from] else { return next }
        let captured = board[m.to]
        next.board[m.from] = nil
        next.board[m.to] = m.promotion.map { Piece(kind: $0, white: piece.white) } ?? piece
        if isEnPassant(m) {
            next.board[Square.row(m.from) * 8 + Square.file(m.to)] = nil
        }
        if isCastle(m) {
            let kingSide = m.to > m.from
            let rookFrom = kingSide ? m.from + 3 : m.from - 4
            let rookTo = kingSide ? m.from + 1 : m.from - 1
            next.board[rookTo] = next.board[rookFrom]
            next.board[rookFrom] = nil
        }
        next.enPassant = nil
        if piece.kind == .pawn && abs(m.to - m.from) == 16 { next.enPassant = (m.to + m.from) / 2 }
        // Castling rights fall away when a king or rook leaves home, or a rook is taken at home.
        for sq in [m.from, m.to] {
            switch sq {
            case 60: next.castleWK = false; next.castleWQ = false
            case 4: next.castleBK = false; next.castleBQ = false
            case 63: next.castleWK = false
            case 56: next.castleWQ = false
            case 7: next.castleBK = false
            case 0: next.castleBQ = false
            default: break
            }
        }
        next.halfmove = (piece.kind == .pawn || captured != nil) ? 0 : halfmove + 1
        if !whiteToMove { next.fullmove += 1 }
        next.whiteToMove.toggle()
        return next
    }

    // MARK: Notation

    func san(_ m: Move) -> String {
        guard let piece = board[m.from] else { return m.uci }
        var text: String
        if isCastle(m) {
            text = m.to > m.from ? "O-O" : "O-O-O"
        } else {
            let capture = board[m.to] != nil || isEnPassant(m)
            text = piece.letter
            if piece.kind == .pawn {
                if capture { text += String(Square.name(m.from).prefix(1)) }
            } else {
                let rivals = legalMoves().filter { $0.to == m.to && $0.from != m.from && board[$0.from] == piece }
                if !rivals.isEmpty {
                    let sameFile = rivals.contains { Square.file($0.from) == Square.file(m.from) }
                    let sameRow = rivals.contains { Square.row($0.from) == Square.row(m.from) }
                    let name = Square.name(m.from)
                    if !sameFile { text += String(name.prefix(1)) }
                    else if !sameRow { text += String(name.suffix(1)) }
                    else { text += name }
                }
            }
            if capture { text += "x" }
            text += Square.name(m.to)
            if let promo = m.promotion { text += "=" + String(promo.rawValue).uppercased() }
        }
        let next = applying(m)
        if next.sideInCheck { text += next.legalMoves().isEmpty ? "#" : "+" }
        return text
    }

    // MARK: Draw rules

    /// The part of a position that counts for repetition: placement, side to move, castling rights,
    /// and the en passant square only when an en passant capture is actually possible.
    var repetitionKey: String {
        let parts = fen.split(separator: " ")
        let ep = enPassant.flatMap { target in legalMoves().contains(where: { isEnPassant($0) }) ? Square.name(target) : nil } ?? "-"
        return "\(parts[0]) \(parts[1]) \(parts[2]) \(ep)"
    }

    /// True when neither side can ever checkmate: K v K, K+minor v K, or bishops all on one colour.
    var insufficientMaterial: Bool {
        var minors: [(Piece, Int)] = []
        for s in 0..<64 {
            guard let p = board[s], p.kind != .king else { continue }
            if p.kind == .pawn || p.kind == .rook || p.kind == .queen { return false }
            minors.append((p, s))
        }
        if minors.count <= 1 { return true }
        // Any number of bishops, all on squares of one colour, can never mate.
        let bishops = minors.filter { $0.0.kind == .bishop }
        guard bishops.count == minors.count else { return false }
        let colours = Set(bishops.map { (Square.row($0.1) + Square.file($0.1)) % 2 })
        return colours.count == 1
    }

    /// Whether `white` has anything besides the king, which decides a flag against a bare king.
    func hasMatingMaterial(white: Bool) -> Bool {
        board.contains { $0 != nil && $0!.white == white && $0!.kind != .king }
    }
}

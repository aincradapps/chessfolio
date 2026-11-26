// Checks the move generator against published perft counts, and the draw rules.
// Built by the helper with: swiftc App/Game/Position.swift App/Game/GameSetup.swift App/Game/GameStore.swift Tools/perft/main.swift
import Foundation

func perft(_ p: Position, _ depth: Int) -> Int {
    if depth == 0 { return 1 }
    let moves = p.legalMoves()
    if depth == 1 { return moves.count }
    return moves.reduce(0) { $0 + perft(p.applying($1), depth - 1) }
}

var failed = 0
func check(_ ok: Bool, _ label: String) {
    print(ok ? "PASS" : "FAIL", label)
    if !ok { failed += 1 }
}

let cases: [(String, Int, Int)] = [
    (Position.startFEN, 4, 197_281),
    ("r3k2r/p1ppqpb1/bn2pnp1/3PN3/1p2P3/2N2Q1p/PPPBBPPP/R3K2R w KQkq - 0 1", 3, 97_862),
    ("8/2p5/3p4/KP5r/1R3p1k/8/4P1P1/8 w - - 0 1", 4, 43_238),
    ("r3k2r/Pppp1ppp/1b3nbN/nP6/BBP1P3/q4N2/Pp1P2PP/R2Q1RK1 w kq - 0 1", 3, 9_467),
    ("rnbq1k1r/pp1Pbppp/2p5/8/2B5/8/PPP1NnPP/RNBQK2R w KQ - 1 8", 3, 62_379),
    ("r4rk1/1pp1qppp/p1np1n2/2b1p1B1/2B1P1b1/P1NP1N2/1PP1QPPP/R4RK1 w - - 0 10", 3, 89_890),
]
for (fen, depth, expected) in cases {
    let got = perft(Position(fen: fen)!, depth)
    check(got == expected, "perft depth \(depth): \(got) (expected \(expected))  \(fen)")
}

func play(_ p: Position, _ sans: [String]) -> [Position] {
    var list = [p]
    for san in sans {
        let cur = list.last!
        guard let m = cur.legalMoves().first(where: { cur.san($0) == san }) else { print("no move", san); return list }
        list.append(cur.applying(m))
    }
    return list
}

let p = Position(fen: "r1bqkbnr/pppp1ppp/2n5/4p3/2B1P3/5Q2/PPPP1PPP/RNB1K1NR w KQkq - 2 3")!
check(p.san(Move(from: Square.parse("f3")!, to: Square.parse("f7")!)) == "Qxf7#", "SAN with mate sign")

// Draw rules
check(Position(fen: "8/8/4k3/8/8/4K3/8/8 w - - 0 1")!.insufficientMaterial, "K v K is a draw")
check(Position(fen: "8/8/4k3/8/8/4KB2/8/8 w - - 0 1")!.insufficientMaterial, "K+B v K is a draw")
check(Position(fen: "8/8/4k3/8/8/4KN2/8/8 w - - 0 1")!.insufficientMaterial, "K+N v K is a draw")
check(Position(fen: "8/8/4k1b1/8/8/4KB2/8/8 w - - 0 1")!.insufficientMaterial, "bishops on one colour is a draw")
check(!Position(fen: "8/8/4kb2/8/8/4KB2/8/8 w - - 0 1")!.insufficientMaterial, "bishops on both colours play on")
check(!Position(fen: "8/8/4k3/8/8/3NKN2/8/8 w - - 0 1")!.insufficientMaterial, "two knights play on")
check(!Position(fen: "8/8/4k3/8/8/4K3/4P3/8 w - - 0 1")!.insufficientMaterial, "a pawn plays on")

let shuffle = play(Position(fen: Position.startFEN)!, ["Nf3", "Nf6", "Ng1", "Ng8", "Nf3", "Nf6", "Ng1", "Ng8"])
let startKey = shuffle[0].repetitionKey
check(shuffle.filter { $0.repetitionKey == startKey }.count == 3, "knight shuffle repeats the start three times")

let afterE4 = play(Position(fen: Position.startFEN)!, ["e4"]).last!
check(afterE4.enPassant != nil && afterE4.repetitionKey.hasSuffix(" -"), "en passant square ignored when no capture is possible")
let epLive = Position(fen: "rnbqkbnr/ppp1pppp/8/8/3pP3/8/PPPP1PPP/RNBQKBNR b KQkq e3 0 3")!
check(epLive.repetitionKey.hasSuffix(" e3"), "en passant square counts when a capture is possible")

check(!Position(fen: "8/8/4k3/8/8/4K3/8/8 w - - 0 1")!.hasMatingMaterial(white: true), "a bare king cannot win on time")
check(Position(fen: "8/8/4k3/8/8/4K3/4P3/8 w - - 0 1")!.hasMatingMaterial(white: true), "king and pawn can win on time")

// Promotion offers all four pieces
let promo = Position(fen: "8/4P3/8/8/8/k7/8/K7 w - - 0 1")!.legalMoves().filter { $0.promotion != nil }
check(promo.count == 4, "a pawn on the seventh has four promotion choices")

// PGN
var record = GameRecord(setup: GameSetup(), startFEN: Position.startFEN, moves: ["e2e4", "e7e5"], sans: ["e4", "e5"],
                        whiteTime: 600, blackTime: 600, flipped: false, result: "1/2-1/2", termination: "Draw agreed")
record.date = Date(timeIntervalSince1970: 0)
check(record.pgn.contains("1. e4 e5 1/2-1/2") && record.pgn.contains("[Black \"Mira\"]") && record.pgn.contains("[TimeControl \"600+5\"]"), "PGN export")


// PGN import: tags, comments, variations, NAGs, glued move numbers and a sloppy promotion.
let sample = """
[Event "Casual"]
[White "Alice"]
[Black "Bob"]
[Result "1-0"]
[TimeControl "300+3"]

1. e4 {best by test} e5 2.Nf3 Nc6 (2... d6 3. d4) 3. Bc4 $1 Nf6?! 4. Ng5 d5 5. exd5 Na5 6. Bb5+ c6 7. dxc6 bxc6 8. Qf3 cxb5?? 9. Qxa8 1-0

[Event "Second"]
[White "?"]
[Black "?"]
[FEN "8/4P3/8/8/8/k7/8/K7 w - - 0 1"]
[Result "*"]

1. e8Q Kb3 2. Qe3+ *
"""
let games = PGN.parse(sample)
check(games.count == 2, "PGN: two games found")
check(games.first?.sans.count == 17 && games.first?.sans[2] == "Nf3", "PGN: moves read past comments, variations and annotations")
let rec = PGN.record(from: games[0])
check(rec?.moves.count == 17 && rec?.result == "1-0" && rec?.setup.whiteName == "Alice" && rec?.setup.time.increment == 3, "PGN: first game imported with its tags")
let rec2 = PGN.record(from: games[1])
check(rec2?.moves.first == "e7e8q" && rec2?.moves.count == 3, "PGN: promotion written as e8Q is understood")
check(Position(fen: Position.startFEN)!.move(fromSAN: "0-0") == nil, "PGN: castling is refused when it isn't legal")
let castle = Position(fen: "r3k2r/8/8/8/8/8/8/R3K2R w KQkq - 0 1")!
check(castle.move(fromSAN: "0-0-0")?.uci == "e1c1" && castle.move(fromSAN: "O-O")?.uci == "e1g1", "PGN: both castling spellings")

print(failed == 0 ? "ALL PASS" : "\(failed) FAILED")

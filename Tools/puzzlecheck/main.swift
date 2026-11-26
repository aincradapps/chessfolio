// Checks every bundled puzzle: its FEN reads, every move is legal, and mate puzzles end in mate.
import Foundation

let text = try! String(contentsOfFile: "App/Resources/puzzles.csv", encoding: .utf8)
var total = 0, bad = 0, mateTagged = 0, mateOK = 0
for line in text.split(whereSeparator: \.isNewline) {
    let f = line.split(separator: ",", omittingEmptySubsequences: false)
    guard f.count >= 5, var p = Position(fen: String(f[1])) else { bad += 1; continue }
    total += 1
    var ok = true
    for uci in f[2].split(separator: " ") {
        guard let m = p.legalMoves().first(where: { $0.uci == uci }) else { ok = false; break }
        p = p.applying(m)
    }
    if !ok { bad += 1; if bad < 5 { print("bad:", line) } }
    if f[4].contains("mateIn") {
        mateTagged += 1
        if ok && p.legalMoves().isEmpty && p.sideInCheck { mateOK += 1 }
    }
}
print("puzzles \(total), illegal \(bad), mate puzzles \(mateTagged), ending in mate \(mateOK)")

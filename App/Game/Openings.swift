import Foundation

/// Opening names from the Lichess chess-openings list (CC0), keyed by position, so transpositions
/// are recognised too. The list ships inside the app as openings.tsv.
enum Openings {
    struct Opening: Hashable {
        let eco: String
        let name: String
    }

    private static let table: [String: Opening] = {
        guard let url = Bundle.main.url(forResource: "openings", withExtension: "tsv"),
              let text = try? String(contentsOf: url, encoding: .utf8) else { return [:] }
        var map: [String: Opening] = [:]
        for line in text.split(whereSeparator: \.isNewline) {
            let parts = line.split(separator: "\t", maxSplits: 2)
            guard parts.count == 3 else { continue }
            map[String(parts[0])] = Opening(eco: String(parts[1]), name: String(parts[2]))
        }
        return map
    }()

    /// The opening for a position key, as made by `Position.repetitionKey`.
    static func opening(forKey key: String) -> Opening? { table[key] }

    /// The most specific opening reached along a game, from its list of position keys.
    static func opening(alongKeys keys: [String]) -> Opening? {
        for key in keys.reversed() { if let o = table[key] { return o } }
        return nil
    }

    /// Replays a game to name its opening.
    static func opening(startFEN: String, moves: [String]) -> Opening? {
        guard var p = Position(fen: startFEN) else { return nil }
        var keys = [p.repetitionKey]
        for uci in moves.prefix(40) {
            guard let m = p.legalMoves().first(where: { $0.uci == uci }) else { break }
            p = p.applying(m)
            keys.append(p.repetitionKey)
        }
        return opening(alongKeys: keys)
    }
}

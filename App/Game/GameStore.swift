import Foundation

/// A game as it is saved: enough to replay it exactly, plus what the library shows.
struct GameRecord: Codable, Identifiable, Hashable {
    var id = UUID()
    var date = Date()
    var setup: GameSetup
    var startFEN: String
    var moves: [String]          // UCI, such as "e2e4"
    var sans: [String]
    var whiteTime: Double
    var blackTime: Double
    var flipped: Bool
    var result: String? = nil    // "1-0", "0-1" or "1/2-1/2"
    var termination: String? = nil
    /// Opening name, worked out when the game is saved.
    var opening: String? = nil
    /// Imported from a PGN file: kept in the library, left out of your record.
    var imported: Bool? = nil
    var event: String? = nil

    var whiteName: String { setup.name(white: true) }
    var blackName: String { setup.name(white: false) }

    var pgn: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy.MM.dd"
        var tags = [
            ("Event", setup.mode == .engine ? "Game against \(setup.opponent?.name ?? "the engine")"
                      : setup.mode == .watch ? "Engine against engine" : "Two-player game"),
            ("Site", "ChessFolio"),
            ("Date", formatter.string(from: date)),
            ("White", whiteName == "You" ? "Me" : whiteName),
            ("Black", blackName == "You" ? "Me" : blackName),
            ("Result", result ?? "*"),
            ("TimeControl", setup.time.pgn),
        ]
        if let elo = setup.opponent?.elo { tags.append((setup.humanWhite ? "BlackElo" : "WhiteElo", "\(elo)")) }
        if let termination { tags.append(("Termination", termination)) }
        if startFEN != Position.startFEN { tags.append(("SetUp", "1")); tags.append(("FEN", startFEN)) }
        var text = tags.map { "[\($0.0) \"\($0.1)\"]" }.joined(separator: "\n") + "\n\n"
        let blackFirst = Position(fen: startFEN)?.whiteToMove == false
        let firstNumber = Position(fen: startFEN)?.fullmove ?? 1
        var line = ""
        for (i, san) in sans.enumerated() {
            let ply = i + (blackFirst ? 1 : 0)
            let number = firstNumber + ply / 2
            if ply % 2 == 0 { line += "\(number). " } else if i == 0 { line += "\(number)... " }
            line += san + " "
        }
        text += line + (result ?? "*") + "\n"
        return text
    }
}

/// Saves the game in progress after every move, and every finished game into the library.
enum GameStore {
    private static var folder: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }
    private static var current: URL { folder.appendingPathComponent("current-game.json") }
    private static var library: URL {
        let url = folder.appendingPathComponent("games", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    static func saveCurrent(_ record: GameRecord) {
        if let data = try? JSONEncoder().encode(record) { try? data.write(to: current, options: .atomic) }
    }

    static func loadCurrent() -> GameRecord? {
        guard let data = try? Data(contentsOf: current) else { return nil }
        return try? JSONDecoder().decode(GameRecord.self, from: data)
    }

    static func clearCurrent() { try? FileManager.default.removeItem(at: current) }

    static func archive(_ record: GameRecord) {
        guard !record.moves.isEmpty, let data = try? JSONEncoder().encode(record) else { return }
        try? data.write(to: library.appendingPathComponent("\(record.id.uuidString).json"), options: .atomic)
    }

    static func all() -> [GameRecord] {
        let files = (try? FileManager.default.contentsOfDirectory(at: library, includingPropertiesForKeys: nil)) ?? []
        return files.compactMap { try? JSONDecoder().decode(GameRecord.self, from: Data(contentsOf: $0)) }
            .sorted { $0.date > $1.date }
    }

    static func delete(_ record: GameRecord) {
        try? FileManager.default.removeItem(at: library.appendingPathComponent("\(record.id.uuidString).json"))
    }
}

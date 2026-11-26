import Foundation

/// One of the eight engine opponents, from about 1320 Elo to Stockfish at full strength.
struct Opponent: Identifiable, Hashable {
    let id: Int
    let name: String
    /// Stockfish's UCI_Elo; nil plays at full strength.
    let elo: Int?
    let blurb: String
    /// How long the engine thinks per move when it is not managing a clock, in milliseconds.
    let thinkMS: Int

    var ratingText: String { elo.map { "\($0)" } ?? "Full strength" }
    var initial: String { String(name.prefix(1)) }

    static let all: [Opponent] = [
        Opponent(id: 1, name: "Ivo", elo: 1320, blurb: "Still learning. Leaves pieces where they can be taken.", thinkMS: 300),
        Opponent(id: 2, name: "Clara", elo: 1500, blurb: "A keen club player who loves to attack.", thinkMS: 400),
        Opponent(id: 3, name: "Mira", elo: 1700, blurb: "Solid and patient. Punishes loose pieces.", thinkMS: 500),
        Opponent(id: 4, name: "Teodor", elo: 1900, blurb: "A strong club player with a good eye for tactics.", thinkMS: 600),
        Opponent(id: 5, name: "Selene", elo: 2100, blurb: "Expert strength. Sharp, accurate, hard to trick.", thinkMS: 700),
        Opponent(id: 6, name: "Viktor", elo: 2400, blurb: "International master level. Rarely blunders.", thinkMS: 900),
        Opponent(id: 7, name: "Anouk", elo: 2750, blurb: "Plays like one of the world's best grandmasters.", thinkMS: 1100),
        Opponent(id: 8, name: "Stockfish", elo: nil, blurb: "The engine at full strength. Beyond any human player.", thinkMS: 2000),
    ]

    static func level(_ id: Int) -> Opponent { all.first { $0.id == id } ?? all[2] }
}

/// Starting time, increment per move and delay per move, in seconds. Zero minutes means untimed.
struct TimeControl: Codable, Hashable {
    var minutes: Double
    var increment: Double = 0
    var delay: Double = 0

    var untimed: Bool { minutes <= 0 }
    var seconds: Double { minutes * 60 }

    var label: String {
        if untimed { return "Untimed" }
        let m = minutes < 1 ? String(format: "%.1f", minutes) : String(Int(minutes))
        var text = "\(m) + \(Int(increment))"
        if delay > 0 { text += " · d\(Int(delay))" }
        return text
    }

    var category: String {
        if untimed { return "Untimed" }
        let estimate = seconds + 40 * increment + 40 * delay
        switch estimate {
        case ..<180: return "Bullet"
        case ..<480: return "Blitz"
        case ..<1500: return "Rapid"
        default: return "Classical"
        }
    }

    /// The PGN TimeControl tag, such as "600+5".
    var pgn: String { untimed ? "-" : "\(Int(seconds))+\(Int(increment))" }

    static let presets: [TimeControl] = [
        TimeControl(minutes: 1), TimeControl(minutes: 2, increment: 1),
        TimeControl(minutes: 3, increment: 2), TimeControl(minutes: 5, increment: 3),
        TimeControl(minutes: 10, increment: 5), TimeControl(minutes: 15, increment: 10),
        TimeControl(minutes: 30), TimeControl(minutes: 60, increment: 30),
        TimeControl(minutes: 0),
    ]
}

/// Everything chosen on the New Game sheet.
struct GameSetup: Codable, Hashable {
    enum Mode: String, Codable { case engine, twoPlayers, watch }

    var mode: Mode = .engine
    var opponentLevel = 3
    /// In an engine game, whether you have the white pieces.
    var humanWhite = true
    var time = TimeControl(minutes: 10, increment: 5)
    /// Casual games allow takebacks and pause when the app leaves the screen.
    var casual = true
    var premoves = true
    /// Names for a two-player game, for head-to-head records. Empty means "White" and "Black".
    var whiteName: String? = nil
    var blackName: String? = nil
    /// In a two-player game, the board turns to face whoever is to move when the phone is opened.
    var handoff: Bool? = nil
    /// A position to start from instead of the usual one, as a FEN string.
    var startFEN: String? = nil
    /// Engine against engine: the opponent playing White (opponentLevel plays Black).
    var whiteLevel: Int? = nil

    var usesHandoff: Bool { mode == .twoPlayers && (handoff ?? true) }

    var opponent: Opponent? { mode == .engine ? Opponent.level(opponentLevel) : nil }

    /// The engine opponent playing this side, if an engine plays it.
    func opponent(white: Bool) -> Opponent? {
        switch mode {
        case .engine: return white != humanWhite ? Opponent.level(opponentLevel) : nil
        case .watch: return Opponent.level(white ? (whiteLevel ?? 3) : opponentLevel)
        case .twoPlayers: return nil
        }
    }

    func name(white: Bool) -> String {
        if mode == .watch {
            let me = opponent(white: white)!.name, other = opponent(white: !white)!.name
            return me == other ? "\(me) (\(white ? "White" : "Black"))" : me
        }
        guard let opponent else {
            let custom = (white ? whiteName : blackName)?.trimmingCharacters(in: .whitespaces) ?? ""
            return custom.isEmpty ? (white ? "White" : "Black") : custom
        }
        return white == humanWhite ? "You" : opponent.name
    }

    func isEngine(white: Bool) -> Bool { mode == .watch || (mode == .engine && white != humanWhite) }
}

extension GameSetup {
    private static let lastKey = "lastSetup"

    /// The settings of the last game started, for Quick game. Defaults to Mira, 10 + 5.
    static var lastUsed: GameSetup {
        get {
            guard let data = UserDefaults.standard.data(forKey: lastKey),
                  var setup = try? JSONDecoder().decode(GameSetup.self, from: data) else { return GameSetup() }
            setup.startFEN = nil
            return setup
        }
        set {
            var setup = newValue
            setup.startFEN = nil
            if let data = try? JSONEncoder().encode(setup) { UserDefaults.standard.set(data, forKey: lastKey) }
        }
    }
}

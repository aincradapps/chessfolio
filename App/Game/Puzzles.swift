import Foundation
import Observation
import SwiftUI

/// One puzzle from the Lichess puzzle database (CC0). The first move is the opponent's; you find the rest.
struct Puzzle: Identifiable, Hashable {
    let id: String
    let fen: String
    let moves: [String]
    let rating: Int
    let themes: [String]
}

/// The ~50,000 puzzles that ship with the app, read once from puzzles.csv.
enum PuzzleBank {
    static let all: [Puzzle] = {
        guard let url = Bundle.main.url(forResource: "puzzles", withExtension: "csv"),
              let text = try? String(contentsOf: url, encoding: .utf8) else { return [] }
        var list: [Puzzle] = []
        list.reserveCapacity(52_000)
        for line in text.split(whereSeparator: \.isNewline) {
            let f = line.split(separator: ",", omittingEmptySubsequences: false)
            guard f.count >= 5, let rating = Int(f[3]) else { continue }
            list.append(Puzzle(id: String(f[0]), fen: String(f[1]), moves: f[2].split(separator: " ").map(String.init),
                               rating: rating, themes: f[4].split(separator: " ").map(String.init)))
        }
        return list
    }()

    /// Practice themes, with the Lichess tag each one draws from.
    static let practiceThemes: [(name: String, tag: String?)] = [
        ("Any", nil), ("Mate in 1", "mateIn1"), ("Mate in 2", "mateIn2"), ("Mate in 3", "mateIn3"),
        ("Forks", "fork"), ("Pins", "pin"), ("Skewers", "skewer"), ("Discovered attacks", "discoveredAttack"),
        ("Sacrifices", "sacrifice"), ("Back-rank mates", "backRankMate"), ("Endgames", "endgame"), ("Promotion", "promotion"),
    ]

    /// Turns a Lichess tag such as "discoveredAttack" or "mateIn2" into words.
    static func describe(_ tag: String) -> String? {
        let hidden: Set = ["short", "long", "veryLong", "oneMove", "master", "masterVsMaster", "superGM", "crushing",
                           "advantage", "equality", "middlegame", "opening", "mate"]
        if hidden.contains(tag) { return nil }
        if tag.hasPrefix("mateIn"), let n = Int(tag.dropFirst(6)) { return "Mate in \(n)" }
        var words = ""
        for ch in tag {
            if ch.isUppercase { words += " " + ch.lowercased() } else { words.append(ch) }
        }
        return words.prefix(1).uppercased() + words.dropFirst()
    }

    /// Today's puzzle: the same for the whole day, a little above beginner strength.
    static func daily(on date: Date = Date()) -> Puzzle? {
        // The shared schedule, so the widget and the app agree.
        if let entry = DailyPuzzles.entry(on: date), let p = all.first(where: { $0.id == entry.id }) { return p }
        let pool = all.filter { (1300...1900).contains($0.rating) }
        guard !pool.isEmpty else { return nil }
        let day = Calendar.current.ordinality(of: .day, in: .era, for: date) ?? 0
        return pool[(day &* 2_654_435_761 & 0x7fff_ffff) % pool.count]
    }
}

/// Your puzzle rating, streaks and history, kept on the phone.
struct PuzzleProgress: Codable {
    var rating: Double = 1500
    var attempts = 0
    var solved = 0
    var streak = 0
    var bestStreak = 0
    var seen: [String] = []
    var dailySolved: [String] = []    // dates as yyyy-MM-dd
    var history: [Double] = []

    private static let key = "puzzleProgress"

    static func load() -> PuzzleProgress {
        guard let data = UserDefaults.standard.data(forKey: key),
              let p = try? JSONDecoder().decode(PuzzleProgress.self, from: data) else { return PuzzleProgress() }
        return p
    }

    func save() {
        if let data = try? JSONEncoder().encode(self) { UserDefaults.standard.set(data, forKey: Self.key) }
    }

    static func dayKey(_ date: Date = Date()) -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: date)
    }

    var dailyDoneToday: Bool { dailySolved.contains(Self.dayKey()) }

    /// Elo against the puzzle's rating. The first twenty puzzles move the rating faster.
    mutating func record(_ puzzle: Puzzle, solved clean: Bool, daily: Bool) {
        let expected = 1 / (1 + pow(10, (Double(puzzle.rating) - rating) / 400))
        let k: Double = attempts < 20 ? 48 : 24
        rating = max(400, rating + k * ((clean ? 1 : 0) - expected))
        attempts += 1
        if clean {
            solved += 1
            streak += 1
            bestStreak = max(bestStreak, streak)
        } else {
            streak = 0
        }
        seen.append(puzzle.id)
        if seen.count > 3000 { seen.removeFirst(seen.count - 3000) }
        history.append(rating)
        if history.count > 200 { history.removeFirst() }
        if daily, clean, !dailyDoneToday { dailySolved.append(Self.dayKey()) }
        save()
    }
}

/// One puzzle being solved: plays the opponent's moves, checks yours, and keeps score.
@MainActor
@Observable
final class PuzzleSession {
    enum State: Equatable { case loading, yourMove, correct, wrong, solved, failed, revealed }

    private(set) var puzzle: Puzzle
    private(set) var board: GameModel
    private(set) var state: State = .loading
    private(set) var progress = PuzzleProgress.load()
    private(set) var ratingChange: Int?
    private(set) var hintSquare: Int?
    var themeTag: String?
    let daily: Bool

    private var step = 1            // index in puzzle.moves of the move you must find next
    private var counted = false     // the rating has already moved for this puzzle
    private var clean = true        // no wrong move and no hint yet

    init(puzzle: Puzzle? = nil, daily: Bool = false) {
        self.daily = daily
        let p = puzzle ?? PuzzleBank.all.first ?? Puzzle(id: "-", fen: Position.startFEN, moves: [], rating: 1500, themes: [])
        self.puzzle = p
        board = Self.makeBoard(p)
        if puzzle == nil { load(next()) } else { begin() }
    }

    private static func makeBoard(_ p: Puzzle) -> GameModel {
        var setup = GameSetup(mode: .twoPlayers)
        setup.time = TimeControl(minutes: 0)
        let model = GameModel(setup: setup, fen: p.fen, persistent: false)
        // You play the side that answers the opening move, so the board faces you.
        model.flipped = Position(fen: p.fen)?.whiteToMove ?? true
        return model
    }

    var youPlayWhite: Bool { !(Position(fen: puzzle.fen)?.whiteToMove ?? true) }
    var acceptsMoves: Bool { state == .yourMove }
    /// Solved without a wrong move or a hint.
    private(set) var solvedClean = false

    var themes: [String] { puzzle.themes.compactMap(PuzzleBank.describe) }

    /// The next puzzle near your rating, in the chosen theme, that you haven't seen.
    func next() -> Puzzle {
        let seen = Set(progress.seen)
        let all = PuzzleBank.all
        for window in [75, 150, 300, 3000] {
            let target = Int(progress.rating)
            let pool = all.filter {
                abs($0.rating - target) <= window && !seen.contains($0.id) && (themeTag == nil || $0.themes.contains(themeTag!))
            }
            if let pick = pool.randomElement() { return pick }
        }
        return all.randomElement() ?? puzzle
    }

    func load(_ p: Puzzle) {
        puzzle = p
        board = Self.makeBoard(p)
        begin()
    }

    private func begin() {
        step = 1
        counted = false
        clean = true
        ratingChange = nil
        hintSquare = nil
        solvedClean = false
        state = .loading
        // The opponent's move that sets the puzzle, after a short pause to see the position.
        Task {
            try? await Task.sleep(for: .milliseconds(700))
            playScripted(0)
            state = .yourMove
        }
    }

    private func playScripted(_ i: Int) {
        guard i < puzzle.moves.count, let m = board.legal.first(where: { $0.uci == puzzle.moves[i] }) else { return }
        withAnimation(.spring(response: 0.42, dampingFraction: 0.84)) { board.play(m) }
    }

    /// Called after you move on the board.
    func check() {
        guard acceptsMoves, let played = board.uciMoves.last, board.uciMoves.count == step + 1 else { return }
        hintSquare = nil
        let expected = puzzle.moves[step]
        // Any move that checkmates is right, even if the database lists another.
        let mates = board.legal.isEmpty && board.position.sideInCheck
        if played == expected || mates {
            step += 1
            if step >= puzzle.moves.count || mates {
                finish(solved: true)
            } else {
                state = .correct
                Task {
                    try? await Task.sleep(for: .milliseconds(450))
                    playScripted(step)
                    step += 1
                    state = .yourMove
                }
            }
        } else {
            clean = false
            if !counted { score(false) }
            state = .wrong
            Task {
                try? await Task.sleep(for: .milliseconds(650))
                withAnimation(.spring(response: 0.38, dampingFraction: 0.84)) { board.undo() }
                if state == .wrong { state = .yourMove }
            }
        }
    }

    func hint() {
        guard acceptsMoves, step < puzzle.moves.count else { return }
        clean = false
        if !counted { score(false) }
        hintSquare = Square.parse(Substring(String(puzzle.moves[step].prefix(2))))
        board.selected = hintSquare
    }

    /// Plays the rest of the solution.
    func reveal() {
        guard state != .solved, state != .revealed else { return }
        if !counted { score(false) }
        state = .revealed
        Task {
            while step < puzzle.moves.count {
                try? await Task.sleep(for: .milliseconds(650))
                playScripted(step)
                step += 1
            }
        }
    }

    private func finish(solved: Bool) {
        if !counted { score(clean) }
        solvedClean = clean
        state = .solved
    }

    private func score(_ clean: Bool) {
        counted = true
        let before = progress.rating
        progress.record(puzzle, solved: clean, daily: daily)
        ratingChange = Int((progress.rating - before).rounded())
    }

    func nextPuzzle() { load(next()) }
}

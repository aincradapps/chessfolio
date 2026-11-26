import AppIntents
import Foundation
import Observation

/// Where a Siri request, a shortcut or a widget tap asks the app to go.
enum Route: Equatable {
    case continueGame
    case newGame(opponent: Int?)
    case puzzles
    case dailyPuzzle
    case games
    case record

    init?(url: URL) {
        guard url.scheme == "duochess" else { return nil }
        switch url.host() {
        case "continue": self = .continueGame
        case "daily": self = .dailyPuzzle
        case "puzzles": self = .puzzles
        case "games": self = .games
        case "record": self = .record
        case "play": self = .newGame(opponent: nil)
        default: return nil
        }
    }
}

@MainActor
@Observable
final class Router {
    static let shared = Router()
    var pending: Route?
}

// MARK: Siri and Shortcuts

enum OpponentChoice: Int, AppEnum {
    case ivo = 1, clara, mira, teodor, selene, viktor, anouk, stockfish

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Opponent"
    static let caseDisplayRepresentations: [OpponentChoice: DisplayRepresentation] = [
        .ivo: "Ivo", .clara: "Clara", .mira: "Mira", .teodor: "Teodor",
        .selene: "Selene", .viktor: "Viktor", .anouk: "Anouk", .stockfish: "Stockfish",
    ]
}

struct PlayEngineIntent: AppIntent {
    static let title: LocalizedStringResource = "Play the engine"
    static let description = IntentDescription("Set up a new game against one of ChessFolio's opponents.")
    static let openAppWhenRun = true

    @Parameter(title: "Opponent")
    var opponent: OpponentChoice?

    @MainActor
    func perform() async throws -> some IntentResult {
        Router.shared.pending = .newGame(opponent: opponent?.rawValue)
        return .result()
    }
}

struct ContinueGameIntent: AppIntent {
    static let title: LocalizedStringResource = "Continue my game"
    static let description = IntentDescription("Open the game you were playing.")
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        Router.shared.pending = .continueGame
        return .result()
    }
}

struct DailyPuzzleIntent: AppIntent {
    static let title: LocalizedStringResource = "Today's puzzle"
    static let description = IntentDescription("Open today's daily puzzle.")
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        Router.shared.pending = .dailyPuzzle
        return .result()
    }
}

struct PuzzlesIntent: AppIntent {
    static let title: LocalizedStringResource = "Solve puzzles"
    static let description = IntentDescription("Start solving puzzles near your rating.")
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        Router.shared.pending = .puzzles
        return .result()
    }
}

struct PuzzleRatingIntent: AppIntent {
    static let title: LocalizedStringResource = "My puzzle rating"
    static let description = IntentDescription("Hear your puzzle rating and streak.")

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let p = PuzzleProgress.load()
        let rating = Int(p.rating.rounded())
        let text = p.attempts == 0
            ? "You haven't tried any puzzles yet. Your rating starts at \(rating)."
            : "Your puzzle rating is \(rating). You've solved \(p.solved) puzzles, and your current streak is \(p.streak)."
        return .result(dialog: IntentDialog(stringLiteral: text))
    }
}

struct DuoChessShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: PlayEngineIntent(), phrases: [
            "Play chess in \(.applicationName)",
            "Play \(\.$opponent) in \(.applicationName)",
            "Start a game in \(.applicationName)",
        ], shortTitle: "Play the engine", systemImageName: "cpu")
        AppShortcut(intent: ContinueGameIntent(), phrases: [
            "Continue my game in \(.applicationName)",
            "Resume \(.applicationName)",
        ], shortTitle: "Continue game", systemImageName: "play.fill")
        AppShortcut(intent: DailyPuzzleIntent(), phrases: [
            "Today's puzzle in \(.applicationName)",
            "Show the daily puzzle in \(.applicationName)",
        ], shortTitle: "Daily puzzle", systemImageName: "calendar")
        AppShortcut(intent: PuzzlesIntent(), phrases: [
            "Solve puzzles in \(.applicationName)",
        ], shortTitle: "Puzzles", systemImageName: "puzzlepiece")
        AppShortcut(intent: PuzzleRatingIntent(), phrases: [
            "What's my puzzle rating in \(.applicationName)",
            "My \(.applicationName) puzzle rating",
        ], shortTitle: "Puzzle rating", systemImageName: "chart.line.uptrend.xyaxis")
    }
}

import SwiftUI

/// Screens that open over Home as pages in one navigation stack, rather than as sheets.
/// The stack is saved with the scene, so leaving the app and coming back (even after iOS
/// has closed it in the background) returns to the same page.
enum Page: Hashable, Codable {
    case games
    case record
    case puzzles(daily: Bool)
    case newGame(GameSetup)
    case review(GameRecord)
    case themes
    case licences
    case matchVideo(GameRecord, ply: Int)
}

extension EnvironmentValues {
    /// Opens a page on top of the current one.
    @Entry var openPage: (Page) -> Void = { _ in }
}

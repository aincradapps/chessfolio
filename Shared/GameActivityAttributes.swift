import ActivityKit
import Foundation

/// The game in progress, shown on the Lock Screen and in the Dynamic Island when you leave DuoChess.
/// Games pause while the app is away, so the clocks are shown as they stood.
struct GameActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var whiteTime: String
        var blackTime: String
        var whiteToMove: Bool
        var lastMove: String?
        var moveNumber: Int
        var paused: Bool
        /// Whose turn it is, in words: "Your move", "Mira to move", "White to move".
        var turn: String
    }

    var whiteName: String
    var blackName: String
    var title: String       // "You v Mira" or "Two players"
    var timeControl: String
}

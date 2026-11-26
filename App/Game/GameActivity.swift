import ActivityKit
import Foundation

/// Hands the game over to the Lock Screen and Dynamic Island while DuoChess is away.
@MainActor
enum GameActivity {
    private static var current: Activity<GameActivityAttributes>?

    static func start(_ model: GameModel) {
        guard ActivityAuthorizationInfo().areActivitiesEnabled, model.outcome == nil, model.moveCount > 0 else { return }
        let attributes = GameActivityAttributes(
            whiteName: model.name(white: true), blackName: model.name(white: false),
            title: "\(model.name(white: true)) v \(model.name(white: false))",
            timeControl: model.setup.time.label)
        let content = ActivityContent(state: state(model), staleDate: nil)
        Task {
            await end()
            current = try? Activity.request(attributes: attributes, content: content)
        }
    }

    static func end() async {
        for activity in Activity<GameActivityAttributes>.activities {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
        current = nil
    }

    private static func state(_ model: GameModel) -> GameActivityAttributes.ContentState {
        let white = model.position.whiteToMove
        let turn: String
        if model.setup.mode == .watch {
            turn = "\(model.name(white: white)) to move"
        } else if model.setup.mode == .engine {
            turn = white == model.setup.humanWhite ? "Your move" : "\(model.setup.opponent?.name ?? "Engine") to move"
        } else {
            turn = "\(model.name(white: white)) to move"
        }
        let ply = model.sans.count
        return .init(whiteTime: model.timeText(white: true), blackTime: model.timeText(white: false),
                     whiteToMove: white,
                     lastMove: model.sans.last.map { "\((ply + 1) / 2)\(ply % 2 == 1 ? "." : "…") \($0)" },
                     moveNumber: (ply + 2) / 2, paused: true, turn: turn)
    }
}

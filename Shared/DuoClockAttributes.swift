import ActivityKit
import Foundation

struct DuoClockAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var activeSide: String
        var moveNumber: Int
        var clockStart: Date
        var clockEnd: Date
    }

    var gameName: String
}

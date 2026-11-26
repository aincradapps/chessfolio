import Foundation

/// The daily puzzle schedule, shared by the app and the widget so both show the same puzzle.
/// Each line: date, Lichess puzzle id, position after the opponent's first move, rating, themes.
enum DailyPuzzles {
    struct Entry {
        let date: String
        let id: String
        let fen: String
        let rating: Int
        let themes: [String]

        /// The side you play: the side to move in the position after the opening move.
        var youPlayWhite: Bool { fen.split(separator: " ").dropFirst().first == "w" }
    }

    static let all: [Entry] = {
        guard let url = Bundle.main.url(forResource: "daily", withExtension: "csv"),
              let text = try? String(contentsOf: url, encoding: .utf8) else { return [] }
        return text.split(whereSeparator: \.isNewline).compactMap { line in
            let f = line.split(separator: ",", omittingEmptySubsequences: false)
            guard f.count >= 5, let rating = Int(f[3]) else { return nil }
            return Entry(date: String(f[0]), id: String(f[1]), fen: String(f[2]), rating: rating,
                         themes: f[4].split(separator: " ").map(String.init))
        }
    }()

    static func dayKey(_ date: Date) -> String {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: date)
    }

    static func entry(on date: Date = Date()) -> Entry? {
        let key = dayKey(date)
        if let e = all.first(where: { $0.date == key }) { return e }
        // Past the end of the list: cycle through it.
        guard !all.isEmpty else { return nil }
        let day = Calendar.current.ordinality(of: .day, in: .era, for: date) ?? 0
        return all[day % all.count]
    }
}

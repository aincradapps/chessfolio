import Foundation

/// Finished reviews, kept on the phone so a game isn't analysed again each time it's opened.
/// A review is dropped once it hasn't been opened for the chosen period (a week by default).
enum ReviewStore {
    struct Saved: Codable {
        var moves: [String]
        var evals: [ReviewModel.Eval?]
        var grades: [ReviewModel.Grade?]
        var accuracy: [Double?]
        var coach: [Int: String]
        var lastOpened: Date
    }

    /// How long to keep a review after it was last opened.
    enum Keep: Int, CaseIterable, Identifiable {
        case week = 7, month = 30, threeMonths = 90
        var id: Int { rawValue }
        var label: String {
            switch self {
            case .week: "1 week"
            case .month: "1 month"
            case .threeMonths: "3 months"
            }
        }
    }

    private static let keepKey = "reviewRetentionDays"

    static var keep: Keep {
        get { Keep(rawValue: UserDefaults.standard.integer(forKey: keepKey)) ?? .week }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: keepKey); purge() }
    }

    private static var folder: URL {
        let url = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("reviews")
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private static func file(_ id: UUID) -> URL { folder.appendingPathComponent("\(id.uuidString).json") }

    private static func expired(_ saved: Saved) -> Bool {
        saved.lastOpened.addingTimeInterval(Double(keep.rawValue) * 86_400) < Date()
    }

    static func has(_ record: GameRecord) -> Bool {
        FileManager.default.fileExists(atPath: file(record.id).path)
    }

    /// The saved review for this game, if it is still current. Opening it restarts the clock.
    static func load(_ record: GameRecord) -> Saved? {
        guard let data = try? Data(contentsOf: file(record.id)),
              var saved = try? JSONDecoder().decode(Saved.self, from: data) else { return nil }
        guard saved.moves == record.moves, !expired(saved) else { delete(record.id); return nil }
        saved.lastOpened = Date()
        write(saved, id: record.id)
        return saved
    }

    static func save(_ saved: Saved, for record: GameRecord) { write(saved, id: record.id) }

    private static func write(_ saved: Saved, id: UUID) {
        if let data = try? JSONEncoder().encode(saved) { try? data.write(to: file(id), options: .atomic) }
    }

    static func delete(_ id: UUID) { try? FileManager.default.removeItem(at: file(id)) }

    /// Removes reviews that have passed the keep period.
    static func purge() {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        for url in files where url.pathExtension == "json" {
            guard let data = try? Data(contentsOf: url), let saved = try? JSONDecoder().decode(Saved.self, from: data) else {
                try? FileManager.default.removeItem(at: url); continue
            }
            if expired(saved) { try? FileManager.default.removeItem(at: url) }
        }
    }
}

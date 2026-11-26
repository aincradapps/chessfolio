import Foundation
import Observation

/// Every test writes here. The file is what gets shared back after a session.
@MainActor
@Observable
final class LabLog {
    static let shared = LabLog()

    private(set) var lines: [String] = []
    let fileURL: URL

    private init() {
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        fileURL = documents.appendingPathComponent("duochess-lab-report.txt")
        if let existing = try? String(contentsOf: fileURL, encoding: .utf8) {
            lines = existing.split(separator: "\n").map(String.init)
        }
    }

    func add(_ section: String, _ message: String) {
        let stamp = ISO8601DateFormatter().string(from: Date())
        lines.append("\(stamp) [\(section)] \(message)")
        try? (lines.joined(separator: "\n") + "\n").write(to: fileURL, atomically: true, encoding: .utf8)
    }

    func clear() {
        lines.removeAll()
        try? FileManager.default.removeItem(at: fileURL)
    }
}

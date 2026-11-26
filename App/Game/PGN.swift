import Foundation

/// Reads games from PGN text, the standard file format for chess games.
enum PGN {
    struct Game {
        var tags: [String: String] = [:]
        var sans: [String] = []
    }

    /// Splits a file into games and reads each one's tags and moves.
    static func parse(_ text: String) -> [Game] {
        var games: [Game] = []
        var current = Game()
        var movetext = ""
        var inMoves = false
        func finish() {
            current.sans = moves(in: movetext)
            if !current.sans.isEmpty || !current.tags.isEmpty { games.append(current) }
            current = Game(); movetext = ""; inMoves = false
        }
        for raw in text.replacingOccurrences(of: "\r", with: "").split(separator: "\n", omittingEmptySubsequences: false) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("[") && line.hasSuffix("]") {
                if inMoves { finish() }
                let inner = line.dropFirst().dropLast()
                if let space = inner.firstIndex(of: " ") {
                    let key = String(inner[..<space])
                    let value = inner[inner.index(after: space)...].trimmingCharacters(in: .whitespaces).trimmingCharacters(in: CharacterSet(charactersIn: "\""))
                    current.tags[key] = value
                }
            } else if !line.isEmpty {
                inMoves = true
                movetext += " " + line
            }
        }
        finish()
        return games
    }

    /// The moves of one game, without comments, variations, numbers, annotations or the result.
    static func moves(in movetext: String) -> [String] {
        var clean = ""
        var depth = 0, inComment = false, inLineComment = false
        for ch in movetext {
            if inLineComment { if ch == "\n" { inLineComment = false }; continue }
            if inComment { if ch == "}" { inComment = false }; continue }
            switch ch {
            case "{": inComment = true
            case ";": inLineComment = true
            case "(": depth += 1
            case ")": depth = max(0, depth - 1)
            default: if depth == 0 { clean.append(ch) }
            }
        }
        var sans: [String] = []
        for token in clean.split(whereSeparator: { $0 == " " || $0 == "\t" || $0 == "\n" }) {
            var t = String(token)
            if ["1-0", "0-1", "1/2-1/2", "*"].contains(t) || t.hasPrefix("$") { continue }
            // "12." or "12..." alone, or glued to a move as in "12.e4".
            if let dot = t.lastIndex(of: "."), t[..<dot].allSatisfy({ $0.isNumber || $0 == "." }) {
                t = String(t[t.index(after: dot)...])
            }
            t = t.trimmingCharacters(in: CharacterSet(charactersIn: "!?"))
            if !t.isEmpty { sans.append(t) }
        }
        return sans
    }

    /// Turns a game into a library record, or nil if its moves don't follow the rules.
    static func record(from game: Game) -> GameRecord? {
        let startFEN = game.tags["FEN"] ?? Position.startFEN
        guard var p = Position(fen: startFEN) else { return nil }
        var uci: [String] = [], sans: [String] = []
        for san in game.sans {
            guard let m = p.move(fromSAN: san) else { break }
            sans.append(p.san(m))
            uci.append(m.uci)
            p = p.applying(m)
        }
        guard !uci.isEmpty else { return nil }
        var setup = GameSetup(mode: .twoPlayers)
        setup.whiteName = game.tags["White"].flatMap { $0 == "?" ? nil : $0 }
        setup.blackName = game.tags["Black"].flatMap { $0 == "?" ? nil : $0 }
        if let tc = game.tags["TimeControl"], let base = Double(tc.split(separator: "+").first ?? "") {
            setup.time = TimeControl(minutes: base / 60, increment: Double(tc.split(separator: "+").dropFirst().first ?? "") ?? 0)
        } else {
            setup.time = TimeControl(minutes: 0)
        }
        var record = GameRecord(setup: setup, startFEN: startFEN, moves: uci, sans: sans,
                                whiteTime: 0, blackTime: 0, flipped: false)
        let result = game.tags["Result"] ?? "*"
        record.result = ["1-0", "0-1", "1/2-1/2"].contains(result) ? result : nil
        record.termination = game.tags["Termination"]
        record.imported = true
        record.event = game.tags["Event"].flatMap { $0 == "?" ? nil : $0 }
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy.MM.dd"
        if let d = game.tags["Date"].flatMap(formatter.date(from:)) { record.date = d }
        record.opening = Openings.opening(startFEN: startFEN, moves: uci)?.name
        return record
    }
}

extension Position {
    /// The legal move a SAN string names, accepting common variations such as "0-0", "e8Q" or a missing "x".
    func move(fromSAN raw: String) -> Move? {
        func norm(_ s: String) -> String {
            s.replacingOccurrences(of: "0", with: "O")
                .filter { !"+#!?=x×".contains($0) }
        }
        let target = norm(raw)
        let moves = legalMoves()
        if let exact = moves.first(where: { norm(san($0)) == target }) { return exact }
        // Over-specified moves, such as "Ngf3" when only one knight can reach f3.
        return moves.first { m in
            let s = norm(san(m))
            guard let last = s.last, let tLast = target.last, last == tLast, s.first == target.first else { return false }
            return target.hasSuffix(String(s.dropFirst())) && s.count < target.count
        }
    }
}

import CoreTransferable
import UniformTypeIdentifiers

/// A game shared as a real .pgn file (rather than loose text), named after the players and date.
struct PGNFile: Transferable {
    let record: GameRecord

    var fileName: String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        let raw = "\(record.whiteName) v \(record.blackName) \(f.string(from: record.date))"
        let safe = raw.components(separatedBy: CharacterSet(charactersIn: "/\\:?%*|\"<>")).joined(separator: "-")
        return safe + ".pgn"
    }

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .plainText) { file in
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent("share-\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let url = folder.appendingPathComponent(file.fileName)
            try file.record.pgn.write(to: url, atomically: true, encoding: .utf8)
            return SentTransferredFile(url)
        }
        .suggestedFileName { $0.fileName }
    }
}


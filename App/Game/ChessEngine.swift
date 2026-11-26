import Foundation

/// Plays moves for the engine opponents. It shares the in-process Stockfish with the Lab tests,
/// listening to its output through `EngineClient`. One search runs at a time.
@MainActor
final class ChessEngine {
    static let shared = ChessEngine()

    struct Clock {
        let whiteMS: Int, blackMS: Int, incrementMS: Int
    }

    /// The last evaluation in centipawns, from the side that was searching.
    private(set) var lastScore: Int?

    private var ready = false
    private var waiting: [(prefix: String, continuation: CheckedContinuation<String, Never>)] = []
    private var searching = false
    private var currentElo: Int?? = .none
    private var multiPV = 1
    /// Receives each line of analysis while `analyze` runs.
    private var analysisHandler: ((AnalysisLine) -> Void)?

    /// One of the engine's candidate lines, scored from the side to move.
    struct AnalysisLine {
        let rank: Int
        let depth: Int
        let centipawns: Int?
        let mate: Int?
        let moves: [String]
    }

    private init() {}

    private func handle(_ line: String) {
        if let analysisHandler, line.hasPrefix("info "), line.contains(" pv "), let parsed = Self.parse(line) {
            analysisHandler(parsed)
        }
        if line.hasPrefix("info "), let range = line.range(of: " score cp ") {
            lastScore = Int(line[range.upperBound...].split(separator: " ").first ?? "")
        } else if line.hasPrefix("info "), let range = line.range(of: " score mate ") {
            let n = Int(line[range.upperBound...].split(separator: " ").first ?? "") ?? 0
            lastScore = n > 0 ? 10_000 : -10_000
        }
        if let index = waiting.firstIndex(where: { line.hasPrefix($0.prefix) }) {
            waiting.remove(at: index).continuation.resume(returning: line)
        }
    }

    private func send(_ command: String) { sf_send(command) }

    private func wait(for prefix: String) async -> String {
        await withCheckedContinuation { waiting.append((prefix, $0)) }
    }

    private func prepare() async {
        EngineClient.shared.listener = { [weak self] line in self?.handle(line) }
        EngineClient.shared.start()
        guard !ready else { return }
        send("uci")
        _ = await wait(for: "uciok")
        send("setoption name Threads value 2")
        send("setoption name Hash value 128")
        send("isready")
        _ = await wait(for: "readyok")
        ready = true
    }

    private func setStrength(_ elo: Int?) async {
        guard currentElo != .some(elo) else { return }
        if let elo {
            send("setoption name UCI_LimitStrength value true")
            send("setoption name UCI_Elo value \(elo)")
        } else {
            send("setoption name UCI_LimitStrength value false")
        }
        send("isready")
        _ = await wait(for: "readyok")
        currentElo = .some(elo)
    }

    private func setMultiPV(_ n: Int) {
        guard multiPV != n else { return }
        send("setoption name MultiPV value \(n)")
        multiPV = n
    }

    private static func parse(_ line: String) -> AnalysisLine? {
        let words = line.split(separator: " ").map(String.init)
        func value(_ key: String) -> Int? { words.firstIndex(of: key).flatMap { $0 + 1 < words.count ? Int(words[$0 + 1]) : nil } }
        guard let depth = value("depth"), let pvIndex = words.firstIndex(of: "pv") else { return nil }
        // Partial results after a stop carry an upper or lower bound; skip them.
        if words.contains("upperbound") || words.contains("lowerbound") { return nil }
        let cp = words.firstIndex(of: "cp").flatMap { Int(words[$0 + 1]) }
        let mate = words.firstIndex(of: "mate").flatMap { Int(words[$0 + 1]) }
        return AnalysisLine(rank: value("multipv") ?? 1, depth: depth, centipawns: cp, mate: mate,
                            moves: Array(words[(pvIndex + 1)...]))
    }

    /// Runs a full-strength search with several lines until cancelled, reporting as it deepens.
    /// Any game move cancels it first, so it never slows the opponent down.
    func analyze(startFEN: String, moves: [String], lines: Int = 3, onLine: @escaping (AnalysisLine) -> Void) async {
        await cancel()
        await prepare()
        await setStrength(nil)
        setMultiPV(lines)
        searching = true
        analysisHandler = onLine
        let list = moves.isEmpty ? "" : " moves " + moves.joined(separator: " ")
        send("position fen \(startFEN)\(list)")
        send("go infinite")
        _ = await wait(for: "bestmove")
        analysisHandler = nil
        searching = false
    }

    struct Evaluation {
        /// From the side to move.
        let centipawns: Int?
        let mate: Int?
        let best: String?
    }

    /// A quick full-strength look at one position, for game review.
    func evaluate(startFEN: String, moves: [String], milliseconds: Int) async -> Evaluation {
        await cancel()
        await prepare()
        await setStrength(nil)
        setMultiPV(1)
        searching = true
        var last: AnalysisLine?
        analysisHandler = { line in if line.rank == 1 { last = line } }
        let list = moves.isEmpty ? "" : " moves " + moves.joined(separator: " ")
        send("position fen \(startFEN)\(list)")
        send("go movetime \(milliseconds)")
        let line = await wait(for: "bestmove")
        analysisHandler = nil
        searching = false
        let best = line.split(separator: " ").dropFirst().first.map(String.init)
        return Evaluation(centipawns: last?.centipawns, mate: last?.mate, best: best == "(none)" ? nil : best)
    }

    /// Stops any search in progress and waits for it to report, so the next one starts clean.
    func cancel() async {
        guard searching else { return }
        send("stop")
        while searching { try? await Task.sleep(for: .milliseconds(20)) }
    }

    /// The engine's move in UCI form, such as "e7e5", or nil if it has none.
    func bestMove(startFEN: String, moves: [String], opponent: Opponent, clock: Clock?) async -> String? {
        await cancel()
        await prepare()
        await setStrength(opponent.elo)
        setMultiPV(1)
        searching = true
        defer { searching = false }
        lastScore = nil
        let list = moves.isEmpty ? "" : " moves " + moves.joined(separator: " ")
        send("position fen \(startFEN)\(list)")
        // Each opponent thinks for its own fixed time, but never more than a fair slice of its clock,
        // so even full strength answers briskly in fast games.
        var ms = opponent.thinkMS
        if let clock {
            let own = moves.count % 2 == 0 ? clock.whiteMS : clock.blackMS
            ms = min(ms, max(60, own / 30 + clock.incrementMS * 3 / 4))
        }
        send("go movetime \(ms)")
        let line = await wait(for: "bestmove")
        let move = line.split(separator: " ").dropFirst().first.map(String.init)
        return move == "(none)" ? nil : move
    }
}

import Foundation
import SwiftUI

/// Plays random legal moves against each engine level, to prove the engine answers every move,
/// respects the rules and finishes games. Run with -autorun enginegame.
enum EngineSelfTest {
    @MainActor
    static func run() async {
        for level in [1, 4, 8] {
            var setup = GameSetup()
            setup.opponentLevel = level
            setup.humanWhite = level != 4
            setup.time = TimeControl(minutes: level == 8 ? 3 : 0, increment: 2)
            let model = GameModel(setup: setup, persistent: false)
            model.begin()
            let started = Date()
            var engineMoves = 0
            while model.outcome == nil && model.moveCount < 80 && Date().timeIntervalSince(started) < 90 {
                if model.engineToMove {
                    let before = model.moveCount
                    var waited = 0
                    while model.moveCount == before && waited < 400 {
                        try? await Task.sleep(for: .milliseconds(50)); waited += 1
                    }
                    if model.moveCount == before { LabLog.shared.add("enginegame", "level \(level): engine did not move"); break }
                    engineMoves += 1
                } else if let move = model.legal.randomElement() {
                    model.play(move.promotion == nil ? move : Move(from: move.from, to: move.to, promotion: .queen))
                }
            }
            model.stop()
            let result = model.outcome.map { "\($0.result) by \($0.reason)" } ?? "unfinished after \(model.moveCount) plies"
            LabLog.shared.add("enginegame", "level \(level) (\(Opponent.level(level).name)): \(engineMoves) engine moves, \(result), white \(Int(model.whiteTime)) s, black \(Int(model.blackTime)) s. \(model.sans.prefix(12).joined(separator: " "))")
        }
    }

    /// Analysis, then an engine move, then analysis again: the engine move must not be cut short.
    @MainActor
    static func analysis() async {
        let a = AnalysisModel()
        a.analyze(startFEN: Position.startFEN, moves: ["e2e4", "e7e5", "g1f3"])
        try? await Task.sleep(for: .seconds(3))
        LabLog.shared.add("analysis", "lines \(a.lines.count): " + a.lines.map { "\($0.scoreText) \($0.text) (d\($0.depth))" }.joined(separator: " | "))
        // A picture of the panel, for checking its look.
        for theme in [DuoTheme.midnight, .atelier] {
            let panel = AnalysisPanel(theme: theme, analysis: a, hiddenReason: nil)
                .frame(width: 393).padding(20).background(ThemeBackground(theme: theme))
            let r = ImageRenderer(content: panel)
            r.scale = 2
            let folder = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("snapshots")
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            if let data = r.uiImage?.pngData() { try? data.write(to: folder.appendingPathComponent("panel-\(theme.rawValue).png")) }
        }
        a.detach()
        let started = Date()
        let move = await ChessEngine.shared.bestMove(startFEN: Position.startFEN, moves: ["e2e4"], opponent: Opponent.level(5), clock: nil)
        LabLog.shared.add("analysis", "engine reply \(move ?? "none") after \(String(format: "%.2f", Date().timeIntervalSince(started))) s (expected about 0.7 s)")
        a.analyze(startFEN: Position.startFEN, moves: ["e2e4", move ?? "e7e5"])
        try? await Task.sleep(for: .seconds(2))
        LabLog.shared.add("analysis", "after reply, lines \(a.lines.count), eval \(String(format: "%.2f", a.evaluation)), best \(a.lines.first?.text ?? "-")")
        a.stop()
    }

    /// Reviews a short game with a known blunder, and logs the ratings and accuracy.
    @MainActor
    static func review() async {
        let pgn = """
        [White "Alice"]
        [Black "Bob"]
        [Result "1-0"]

        1. e4 e5 2. Bc4 Nc6 3. Qh5 Nf6 4. Qxf7# 1-0
        """
        guard let game = PGN.parse(pgn).first, let record = PGN.record(from: game) else {
            LabLog.shared.add("review", "could not read the sample game"); return
        }
        LabLog.shared.add("review", "opening: \(record.opening ?? "none")")
        let model = ReviewModel(record: record)
        let started = Date()
        model.start()
        while !model.done && Date().timeIntervalSince(started) < 60 { try? await Task.sleep(for: .milliseconds(200)) }
        let grades = (1...model.plies).map { i in "\(model.sans[i - 1]) \(model.grades[i]?.label ?? "-")" }
        LabLog.shared.add("review", "done \(model.done) in \(Int(Date().timeIntervalSince(started))) s; accuracy White \(Int(model.accuracy(white: true) ?? -1)), Black \(Int(model.accuracy(white: false) ?? -1))")
        let again = ReviewModel(record: record)
        LabLog.shared.add("review", "reopened: saved review used \(again.done), accuracy White \(Int(again.accuracy(white: true) ?? -1)); kept \(ReviewStore.keep.label)")
        LabLog.shared.add("review", grades.joined(separator: ", "))
        model.go(to: 5, animated: false)
        Snapshots.active = true
        let folder = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("snapshots")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for (theme, size) in [(DuoTheme.midnight, CGSize(width: 890, height: 626)), (.atelier, CGSize(width: 466, height: 678))] {
            let r = ImageRenderer(content: ReviewView(theme: theme, model: model).frame(width: size.width, height: size.height))
            r.scale = 2
            r.proposedSize = ProposedViewSize(size)
            if let data = r.uiImage?.pngData() { try? data.write(to: folder.appendingPathComponent("review-\(theme.rawValue).png")) }
        }
        Snapshots.active = false
    }

    /// Solves one puzzle correctly and fails another, checking the rating moves the right way.
    @MainActor
    static func puzzles() async {
        LabLog.shared.add("puzzles", "bank holds \(PuzzleBank.all.count) puzzles; daily is \(PuzzleBank.daily()?.id ?? "none")")
        guard let first = PuzzleBank.all.first(where: { $0.rating > 1400 && $0.moves.count == 4 }),
              let second = PuzzleBank.all.first(where: { $0.rating > 1400 && $0.moves.count == 2 }) else { return }
        // Solve: play each expected move when it is our turn.
        let s1 = PuzzleSession(puzzle: first)
        let before = s1.progress.rating
        var guardCount = 0
        while s1.state != .solved && guardCount < 100 {
            try? await Task.sleep(for: .milliseconds(150))
            guardCount += 1
            if s1.state == .yourMove, let next = first.moves.dropFirst(s1.board.uciMoves.count).first,
               let m = s1.board.legal.first(where: { $0.uci == next }) {
                s1.board.play(m)
                s1.check()
            }
        }
        LabLog.shared.add("puzzles", "solve \(first.id) (\(first.rating)): state \(s1.state), clean \(s1.solvedClean), rating \(Int(before)) to \(Int(s1.progress.rating))")
        // Fail: wait for our turn, then play a legal move that isn't the answer.
        let s2 = PuzzleSession(puzzle: second)
        let before2 = s2.progress.rating
        guardCount = 0
        while s2.state != .yourMove && guardCount < 40 { try? await Task.sleep(for: .milliseconds(100)); guardCount += 1 }
        if let wrong = s2.board.legal.first(where: { $0.uci != second.moves[1] }) {
            s2.board.play(wrong)
            s2.check()
        }
        try? await Task.sleep(for: .milliseconds(900))
        LabLog.shared.add("puzzles", "fail \(second.id) (\(second.rating)): state \(s2.state), board back to \(s2.board.uciMoves.count) moves, rating \(Int(before2)) to \(Int(s2.progress.rating))")
        // A picture of the screen.
        Snapshots.active = true
        let folder = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("snapshots")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for (theme, size) in [(DuoTheme.midnight, CGSize(width: 890, height: 626)), (.emerald, CGSize(width: 466, height: 678))] {
            let r = ImageRenderer(content: PuzzleView(theme: theme).frame(width: size.width, height: size.height))
            r.scale = 2
            r.proposedSize = ProposedViewSize(size)
            if let data = r.uiImage?.pngData() { try? data.write(to: folder.appendingPathComponent("puzzle-\(theme.rawValue).png")) }
        }
        Snapshots.active = false
    }

    /// A few finished games of each kind for checking the library's colours.
    static func archiveSamples() {
        let pgn = "[White \"A\"]\n[Black \"B\"]\n[Result \"1-0\"]\n\n1. e4 e5 2. Bc4 Nc6 3. Qh5 Nf6 4. Qxf7# 1-0"
        guard let game = PGN.parse(pgn).first, let base = PGN.record(from: game) else { return }
        let kinds: [(GameSetup.Mode, Bool, String, String)] = [
            (.engine, true, "1-0", "Checkmate"), (.engine, true, "0-1", "Resigned"), (.engine, false, "1/2-1/2", "Agreed"),
            (.twoPlayers, true, "1-0", "Checkmate"), (.twoPlayers, true, "0-1", "Time"),
        ]
        for (i, k) in kinds.enumerated() {
            var r = base
            r.id = UUID()
            r.imported = nil
            r.setup.mode = k.0
            r.setup.humanWhite = k.1
            r.setup.time = TimeControl(minutes: 10, increment: 5)
            r.result = k.2
            r.termination = k.3
            r.date = Date().addingTimeInterval(Double(-i) * 3600)
            GameStore.archive(r)
        }
    }

    /// Pictures of the theme page on both displays.
    @MainActor
    static func themesPage() {
        Snapshots.active = true
        let folder = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("snapshots")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for (name, size) in [("inner", CGSize(width: 890, height: 626)), ("outer", CGSize(width: 466, height: 678))] {
            let r = ImageRenderer(content: ThemePickerView(selection: .constant("midnight"), forcedWidth: size.width).frame(width: size.width, height: size.height))
            r.scale = 2
            r.proposedSize = ProposedViewSize(size)
            if let data = r.uiImage?.pngData() { try? data.write(to: folder.appendingPathComponent("themes-\(name).png")) }
        }
        Snapshots.active = false
    }

    /// Pictures of the viewer's outer-screen board for Spectator Mode.
    @MainActor
    static func spectator() {
        Snapshots.active = true
        let folder = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("snapshots")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var setup = GameSetup(mode: .engine)
        setup.time = TimeControl(minutes: 10, increment: 5)
        let model = GameModel(setup: setup, persistent: false)
        for uci in ["e2e4", "e7e5", "g1f3", "b8c6", "f1b5", "a7a6"] {
            if let m = model.legal.first(where: { $0.uci == uci }) { model.play(m) }
        }
        let recorder = SpectatorRecorder()
        for (name, size, theme) in [("portrait", CGSize(width: 466, height: 678), DuoTheme.midnight), ("landscape", CGSize(width: 678, height: 466), .atelier)] {
            let r = ImageRenderer(content: SpectatorView(model: model, theme: theme, recorder: recorder).frame(width: size.width, height: size.height))
            r.scale = 2
            r.proposedSize = ProposedViewSize(size)
            if let data = r.uiImage?.pngData() { try? data.write(to: folder.appendingPathComponent("spectator-\(name).png")) }
        }
        if let p = DailyPuzzles.entry() {
            let r = ImageRenderer(content: MiniBoard(fen: p.fen, flipped: !p.youPlayWhite).frame(width: 150, height: 150).padding(10).background(Color.black))
            r.scale = 2
            if let data = r.uiImage?.pngData() { try? data.write(to: folder.appendingPathComponent("widget-board.png")) }
            LabLog.shared.add("widget", "daily \(p.date) \(p.id) \(p.rating); app daily \(PuzzleBank.daily()?.id ?? "-")")
        }
        Snapshots.active = false
    }

    /// Two engines play each other for a while; the game should move along on its own.
    @MainActor
    static func watch() async {
        var setup = GameSetup(mode: .watch)
        setup.whiteLevel = 1
        setup.opponentLevel = 2
        setup.time = TimeControl(minutes: 0)
        let model = GameModel(setup: setup, persistent: false)
        model.begin()
        try? await Task.sleep(for: .seconds(25))
        LabLog.shared.add("watch", "\(model.name(white: true)) v \(model.name(white: false)): \(model.moveCount) moves in 25 s, canPickUp \(model.canPickUp(52)), canUndo \(model.canUndo), last \(model.sans.suffix(4).joined(separator: " "))")
    }
}

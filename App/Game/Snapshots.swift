import SwiftUI

/// Renders every pose in every theme to PNG files, so layouts can be checked without folding a phone.
/// Launch with -snapshots; the files land in Documents/snapshots.
enum Snapshots {
    @MainActor static var active = false
    @MainActor private static var done = false

    @MainActor
    static func runIfAsked() {
        guard ProcessInfo.processInfo.arguments.contains("-snapshots"), !active, !done else { return }
        done = true
        active = true
        defer { active = false }
        let poses: [(GameView.Pose, CGSize, CGFloat?)] = [
            (.open, CGSize(width: 890, height: 626), 445),
            (.book, CGSize(width: 890, height: 626), 445),
            (.table, CGSize(width: 626, height: 890), 445),
            (.laptop, CGSize(width: 626, height: 890), 445),
            (.outerPortrait, CGSize(width: 466, height: 678), nil),
            (.outerLandscape, CGSize(width: 678, height: 466), nil),
            // Split View on the inner display: half and two-thirds of its width.
            (.outerPortrait, CGSize(width: 445, height: 626), nil),
            (.outerPortrait, CGSize(width: 594, height: 626), nil),
        ]
        let folder = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("snapshots")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for theme in DuoTheme.allCases {
            for (pose, size, fold) in poses {
                let model = GameModel()
                for san in "e4 e5 Nf3 Nc6 Bb5 a6 Bxc6 dxc6 O-O f6 d4 exd4 Nxd4 c5 Nb3 Qxd1 Rxd1 Bd6".split(separator: " ") {
                    if let move = model.legal.first(where: { model.position.san($0).hasPrefix(String(san)) }) { model.play(move) }
                }
                model.selected = Square.parse("b3")
                let view = GameView(model: model, pose: pose, fold: fold, theme: theme)
                    .frame(width: size.width, height: size.height)
                    .environment(\.colorScheme, theme.colorScheme)
                let renderer = ImageRenderer(content: view)
                renderer.scale = 2
                renderer.proposedSize = ProposedViewSize(size)
                if let data = renderer.uiImage?.pngData() {
                    try? data.write(to: folder.appendingPathComponent("\(theme.rawValue)-\(pose.rawValue)-\(Int(size.width)).png"))
                }
            }
        }
        // The New Game sheet, drawn in place of its scroll view, and an engine game in progress.
        for theme in [DuoTheme.midnight, .atelier] {
            let sheet = Group {
                if Snapshots.active { NewGameFormSnapshot(theme: theme) }
            }
            for (name, size) in [("newgame-inner", CGSize(width: 626, height: 1500)), ("newgame-outer", CGSize(width: 466, height: 1700))] {
                let r = ImageRenderer(content: sheet.frame(width: size.width, height: size.height))
                r.scale = 2
                if let data = r.uiImage?.pngData() { try? data.write(to: folder.appendingPathComponent("\(theme.rawValue)-\(name).png")) }
            }
            var setup = GameSetup()
            setup.opponentLevel = 5
            let model = GameModel(setup: setup, persistent: false)
            for san in "e4 c5 Nf3 d6 d4 cxd4 Nxd4 Nf6 Nc3 a6".split(separator: " ") {
                if let move = model.legal.first(where: { model.position.san($0).hasPrefix(String(san)) }) { model.play(move) }
            }
            model.stop()
            for (pose, size) in [(GameView.Pose.open, CGSize(width: 890, height: 626)), (.outerPortrait, CGSize(width: 466, height: 678))] {
                let view = GameView(model: model, pose: pose, fold: pose == .open ? 445 : nil, theme: theme)
                    .frame(width: size.width, height: size.height)
                let r = ImageRenderer(content: view)
                r.scale = 2
                r.proposedSize = ProposedViewSize(size)
                if let data = r.uiImage?.pngData() { try? data.write(to: folder.appendingPathComponent("\(theme.rawValue)-engine-\(pose.rawValue).png")) }
            }
        }
        let saved = GameRecord(setup: GameSetup(), startFEN: Position.startFEN, moves: ["e2e4", "e7e5"], sans: ["e4", "e5"],
                               whiteTime: 580, blackTime: 590, flipped: false)
        for theme in DuoTheme.allCases {
            for (name, size) in [("home-inner", CGSize(width: 890, height: 626)), ("home-outer", CGSize(width: 466, height: 678)), ("home-innerPortrait", CGSize(width: 626, height: 890)), ("home-outerLandscape", CGSize(width: 678, height: 466))] {
                let view = HomeScreen(theme: theme, current: saved, onContinue: {}, onNew: { _ in }, onGames: {}, onThemes: {})
                    .frame(width: size.width, height: size.height)
                let r = ImageRenderer(content: view)
                r.scale = 2
                r.proposedSize = ProposedViewSize(size)
                if let data = r.uiImage?.pngData() { try? data.write(to: folder.appendingPathComponent("\(theme.rawValue)-\(name).png")) }
            }
        }
        // The Record page, from a made-up history of rated and casual games.
        var sample: [GameRecord] = []
        let results = ["1-0", "1-0", "0-1", "1/2-1/2", "1-0", "1-0", "0-1", "1-0", "1-0", "1/2-1/2", "1-0", "0-1", "1-0", "1-0"]
        for (i, result) in results.enumerated() {
            var setup = GameSetup()
            setup.opponentLevel = [2, 3, 3, 4, 2, 3, 5, 3, 4, 4, 3, 6, 4, 5][i]
            setup.casual = i % 5 == 4
            setup.time = [TimeControl(minutes: 10, increment: 5), TimeControl(minutes: 5, increment: 3)][i % 3 == 0 ? 1 : 0]
            var r = GameRecord(setup: setup, startFEN: Position.startFEN, moves: ["e2e4"], sans: ["e4"],
                               whiteTime: 0, blackTime: 0, flipped: false, result: result, termination: "Checkmate")
            r.date = Date(timeIntervalSinceNow: Double(i - 20) * 86_400)
            sample.append(r)
        }
        for (i, result) in ["1-0", "0-1", "1-0"].enumerated() {
            var setup = GameSetup(mode: .twoPlayers)
            setup.whiteName = i == 1 ? "Arjun" : "VJ"
            setup.blackName = i == 1 ? "VJ" : "Arjun"
            sample.append(GameRecord(setup: setup, startFEN: Position.startFEN, moves: ["e2e4"], sans: ["e4"],
                                     whiteTime: 0, blackTime: 0, flipped: false, result: result, termination: "Checkmate"))
        }
        for theme in [DuoTheme.midnight, .atelier] {
            let r = ImageRenderer(content: RecordView(theme: theme, games: sample).frame(width: 760, height: 1400))
            r.scale = 2
            if let data = r.uiImage?.pngData() { try? data.write(to: folder.appendingPathComponent("\(theme.rawValue)-record.png")) }
        }
        for (kind, name) in [(ResultOverlay.Kind.win, "win"), (.loss, "loss"), (.draw, "draw")] {
            let view = ResultOverlay(theme: .midnight, kind: kind, kingWhite: true,
                                     title: kind == .win ? "You win" : kind == .loss ? "Ivo wins" : "Draw",
                                     detail: kind == .draw ? "Threefold repetition" : "Checkmate",
                                     rematch: {}, newGame: {}, viewBoard: {}, previewStage: 3)
                .frame(width: 890, height: 626)
                .background(ThemeBackground(theme: .midnight))
            let r = ImageRenderer(content: view)
            r.scale = 1
            if let data = r.uiImage?.pngData() { try? data.write(to: folder.appendingPathComponent("result-\(name).png")) }
        }
        LabLog.shared.add("snapshots", "wrote \(DuoTheme.allCases.count * poses.count) files")
    }
}

/// The New Game form without its scroll view, for snapshots.
private struct NewGameFormSnapshot: View {
    let theme: DuoTheme
    var body: some View {
        var setup = GameSetup()
        setup.time = TimeControl(minutes: 15, increment: 10, delay: 2)
        return NewGameView(theme: theme, initial: setup) { _ in }
    }
}

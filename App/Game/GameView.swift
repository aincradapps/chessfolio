import SwiftUI

/// The game screen. It lays itself out for the pose the phone is in:
/// open flat, book, laptop and table on the inner display, and portrait or landscape on the outer one.
struct GameView: View {
    enum Pose: String { case open, book, table, laptop, outerPortrait, outerLandscape }

    @State private var model: GameModel
    @AppStorage("theme") private var themeName = DuoTheme.midnight.rawValue
    @State private var bent = false
    @State private var showLab = false
    @State private var showNewGame = false
    @State private var showGames = false
    @State private var confirmResign = false
    @State private var drawOffer = false
    @State private var notice: String?
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openPage) private var openPage

    // Used by the layout snapshots, which render each pose without a real hinge.
    private let forcedPose: Pose?
    private let forcedFold: CGFloat?
    private let forcedTheme: DuoTheme?

    private let onHome: (() -> Void)?
    private let continuing: Bool
    @State private var autoPaused = false
    @State private var appeared = false
    @State private var recorder = SpectatorRecorder()
    @State private var rise = 0
    @State private var pendingPause: Task<Void, Never>?
    private let motion = MotionWatcher.shared
    @State private var analysis = AnalysisModel()
    @State private var currentPose: Pose = .open
    @State private var resultDismissed = false
    @State private var reviewing: GameRecord?
    @State private var preview: GameModel?
    @State private var previewLine: Int?
    @State private var previewTask: Task<Void, Never>?

    /// `start` begins a new game with that setup; without it the saved game continues.
    init(model: GameModel? = nil, start: GameSetup? = nil, onHome: (() -> Void)? = nil,
         pose: Pose? = nil, fold: CGFloat? = nil, theme: DuoTheme? = nil) {
        self.onHome = onHome
        continuing = model == nil && start == nil
        let args = ProcessInfo.processInfo.arguments
        var fen = Position.startFEN
        if let i = args.firstIndex(of: "-fen"), i + 1 < args.count { fen = args[i + 1].replacingOccurrences(of: "_", with: " ") }
        if let model {
            _model = State(initialValue: model)
        } else if let start {
            _model = State(initialValue: GameModel(setup: start, fen: start.startFEN ?? Position.startFEN))
        } else if fen != Position.startFEN {
            _model = State(initialValue: GameModel(setup: GameSetup(mode: .twoPlayers), fen: fen, persistent: false))
        } else if let saved = GameStore.loadCurrent() {
            _model = State(initialValue: GameModel(record: saved))
        } else {
            _model = State(initialValue: GameModel(setup: GameSetup()))
        }
        forcedPose = pose
        forcedFold = fold
        forcedTheme = theme
    }

    private var theme: DuoTheme { forcedTheme ?? DuoTheme(rawValue: themeName) ?? .midnight }

    var body: some View {
        // The outer reader respects the safe area, so it can report where the Dynamic Island and
        // system edges are; the inner one fills the whole display.
        GeometryReader { safe in
            let insets = safe.safeAreaInsets
            GeometryReader { proxy in
                let size = proxy.size
                let divisions = proxy.foldRegions
                let pose = forcedPose ?? pose(for: size)
                let foldX: CGFloat? = forcedFold ?? divisions.first(where: { $0.height > $0.width })?.midX
                let foldY: CGFloat? = forcedFold ?? divisions.first(where: { $0.width > $0.height })?.midY
                let p = placement(pose, size: size, foldX: foldX, foldY: foldY, insets: insets)
                ZStack(alignment: .topLeading) {
                    ThemeBackground(theme: theme)
                    stage(p, closed: Self.isOuter(pose))
                    if let outcome = model.outcome, !resultDismissed, forcedPose == nil {
                        resultOverlay(outcome)
                            .frame(width: size.width, height: size.height)
                            .transition(.opacity)
                    }
                }
                .frame(width: size.width, height: size.height)
                .onChange(of: pose) { old, new in
                    poseChanged(from: old, to: new)
                    currentPose = new
                    if new != .book { endPreview() }
                    refreshAnalysis()
                }
                .onAppear { currentPose = pose; refreshAnalysis() }
                // Every element keeps its identity across poses, so a fold or rotation glides into place.
                .animation(.spring(response: 0.62, dampingFraction: 0.86), value: LayoutKey(pose: pose, width: size.width, height: size.height))
            }
            .ignoresSafeArea()
        }
        .preferredColorScheme(theme.colorScheme)
        .animation(.easeInOut(duration: 0.45), value: themeName)
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
        .onHingeAngle { angle in
            guard let angle else { bent = false; return }
            // A little hysteresis, so holding the phone near a threshold does not flicker between poses.
            if bent { if angle > 158 || angle < 28 { bent = false } } else if angle < 145 && angle > 38 { bent = true }
        }
        .apply(soundAndSpectator)
        .fullScreenCover(isPresented: $showLab) {
            labHome
                .overlay(alignment: .topTrailing) {
                    Button("Done") { showLab = false }
                        .buttonStyle(.borderedProminent)
                        .padding()
                }
        }
        .alert("Resign this game?", isPresented: $confirmResign) {
            Button("Resign", role: .destructive) { withAnimation(.smooth) { model.resign() } }
            Button("Keep playing", role: .cancel) {}
        } message: {
            Text("The game ends and counts as a loss.")
        }
        .alert(drawQuestion, isPresented: $drawOffer) {
            Button("Accept the draw") { withAnimation(.smooth) { model.agreeDraw() } }
            Button("Decline", role: .cancel) {}
        }
        .overlay(alignment: .top) {
            if let notice {
                Text(notice)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(theme.text)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 10)
                    .background(Capsule().fill(.ultraThinMaterial).overlay(Capsule().strokeBorder(theme.metal.opacity(0.5), lineWidth: 1)))
                    .padding(.top, 24)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .onChange(of: scenePhase) { _, phase in
            // Any game pauses while the app is off screen, and picks up again when you come back.
            // Folding moves the app between displays and makes it inactive for a moment, so a pause
            // waits briefly to be sure the app has really left the screen.
            if phase == .active {
                pendingPause?.cancel()
                pendingPause = nil
                if autoPaused {
                    autoPaused = false
                    model.resume()
                }
            } else if pendingPause == nil, !model.paused, model.outcome == nil, model.moveCount > 0 {
                let immediate = phase == .background
                pendingPause = Task {
                    if !immediate { try? await Task.sleep(for: .milliseconds(900)) }
                    guard !Task.isCancelled else { return }
                    if !model.paused {
                        model.pause()
                        autoPaused = true
                    }
                    pendingPause = nil
                }
            }
        }
        .onChange(of: model.moveCount) { old, new in
            // Hand-off: as soon as a move is made the turn is in transit. Both clocks wait, and the
            // board stays hidden until the next player opens the phone or taps to start.
            // A phone lying flat between two players needs no passing.
            if new > old, model.setup.usesHandoff, !motion.flat, model.outcome == nil {
                withAnimation(.smooth(duration: 0.3)) { model.beginPass() }
            }
        }
        .onChange(of: model.uciMoves) { _, _ in
            endPreview()
            refreshAnalysis()
        }
        .onChange(of: model.outcome) { _, outcome in if outcome == nil { resultDismissed = false } }
        .onChange(of: model.thinking) { _, _ in refreshAnalysis() }
        .onChange(of: model.passing) { _, _ in refreshAnalysis() }
        .onChange(of: model.paused) { _, _ in refreshAnalysis() }
        .onChange(of: model.outcome) { _, _ in refreshAnalysis() }
        .onAppear { motion.start() }
        .onDisappear {
            recorder.stop()
            motion.stop()
            if !model.thinking { analysis.stop() } else { analysis.detach() }
        }
        .onAppear {
            // Coming back from a page opened over the game (Games, a review) changes nothing.
            if appeared { refreshAnalysis(); return }
            appeared = true
            model.begin()
            // Choosing Continue on the home screen is your cue to start the clocks again.
            if continuing && model.paused { model.resume() }
        }
        .task {
            Snapshots.runIfAsked()
        }
    }

    /// Sound and haptics for moves, and Spectator Mode, kept apart to keep the body quick to compile.
    private func soundAndSpectator<V: View>(_ content: V) -> some View {
        content
            .sensoryFeedback(trigger: model.moveCount) { old, new in new > old ? moveHaptic(model.sans.last) : nil }
        // Sound for each move, and a tick each second when your own clock is under ten seconds.
            .onChange(of: model.moveCount) { old, new in
            if new > old, let san = model.sans.last { Sounds.shared.play(san: san) }
        }
            .onChange(of: lowTimeSecond) { _, s in
            if let s, s < 10 { Sounds.shared.play(.tick) }
        }
        // iPhone Duo's outer display puts app toolbars in the system's vertical bar on the right,
        // alongside the Dynamic Island and status bar. Taps in that strip go to the system bar,
        // so the game's controls go there as real toolbar items.
        // The system bar shows where Duo puts controls on the side (outer display, inner open flat).
        // Partly folded or flat on a table the board needs every point, so the bar goes away and
        // Home joins the game's own buttons.
            .toolbar(usesSystemToolbar ? .visible : .hidden, for: .navigationBar)
            .toolbarBackground(.hidden, for: .navigationBar)
            .toolbar { if usesSystemToolbar { systemTools } }
            .tint(theme.metal)
        // Spectator Mode: while the camera films, the outer display shows the live board to a viewer.
            .spectatorScreen(isEnabled: Binding(get: { recorder.recording }, set: { if !$0 { recorder.stop() } }),
                             onAvailability: { recorder.setOuterAvailable($0) },
                             onCameraPress: {
                                 guard recorder.recording else { return }
                                 recorder.markMoment(ply: model.uciMoves.count)
                                 show("Moment marked")
                             }) {
                SpectatorView(model: model, theme: theme, recorder: recorder)
            }
            .onChange(of: model.uciMoves.count) { _, ply in recorder.noteMove(ply: ply) }
            .onChange(of: model.outcome) { _, outcome in
            if let outcome {
                Task { await GameActivity.end() }
                if let w = outcome.whiteWins {
                    let mine = model.setup.mode == .engine ? w == model.setup.humanWhite : true
                    Sounds.shared.play(mine ? .win : .loss)
                } else {
                    Sounds.shared.play(.draw)
                }
            }
            guard outcome != nil, recorder.recording else { return }
            Task {
                try? await Task.sleep(for: .seconds(4))
                if recorder.recording { let saved = recorder.keepsVideo; recorder.stop(); if saved { show("Match video saved") } }
            }
        }
            .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .background:
                recorder.stop()
                // The paused game waits on the Lock Screen and in the Dynamic Island.
                GameActivity.start(model)
            case .active:
                Task { await GameActivity.end() }
            default: break
            }
        }
            .overlay(alignment: .top) {
            if recorder.recording { recordingPill.padding(.top, 6).transition(.opacity.combined(with: .move(edge: .top))) }
        }
            .animation(.smooth(duration: 0.3), value: recorder.recording)
    }

    @ViewBuilder private var labHome: some View {
        if #available(iOS 27.1, *) { HomeView() } else { Text("The Lab needs iOS 27.1") }
    }

    private var drawQuestion: String {
        let other = model.position.whiteToMove ? "Black" : "White"
        return "\(model.position.whiteToMove ? "White" : "Black") offers a draw. \(other), do you accept?"
    }

    private func start(_ setup: GameSetup) {
        model.stop()
        GameStore.clearCurrent()
        withAnimation(.smooth(duration: 0.45)) { model = GameModel(setup: setup) }
        model.begin()
    }

    private func startSpectator(_ lens: SpectatorRecorder.Lens, keepVideo: Bool = true) {
        recorder.lens = lens
        Task {
            await recorder.start(gameID: model.record.id, ply: model.uciMoves.count, keepVideo: keepVideo)
            if let problem = recorder.problem { show(problem) }
            else { show(keepVideo ? "Recording · the viewer's board is on the outer screen" : "The viewer's board is on the outer screen") }
        }
    }

    /// Red dot and running time while Spectator Mode films. Camera Control marks a moment.
    private var recordingPill: some View {
        TimelineView(.periodic(from: .now, by: 1)) { _ in
            HStack(spacing: 7) {
                if recorder.keepsVideo {
                    Circle().fill(Color(hex: 0xE5484D)).frame(width: 8, height: 8)
                    Text(verbatim: SpectatorView.duration(recorder.elapsed))
                        .font(.system(size: 12, weight: .semibold).monospacedDigit())
                        .foregroundStyle(theme.text)
                } else {
                    Image(systemName: "rectangle.on.rectangle").font(.system(size: 11, weight: .semibold)).foregroundStyle(theme.metal)
                    Text("Spectator").font(.system(size: 12, weight: .semibold)).foregroundStyle(theme.text)
                }
                if recorder.momentCount > 0 {
                    Label("\(recorder.momentCount)", systemImage: "camera.shutter.button")
                        .font(.system(size: 11, weight: .medium)).foregroundStyle(theme.metal)
                }
            }
            .padding(.horizontal, 12)
            .frame(height: 28)
            .glass(theme, radius: 14)
        }
    }

    private func show(_ text: String) {
        withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) { notice = text }
        Task {
            try? await Task.sleep(for: .seconds(2.4))
            withAnimation(.easeOut(duration: 0.3)) { notice = nil }
        }
    }

    // MARK: End of game

    private func resultOverlay(_ outcome: GameModel.Outcome) -> some View {
        let kind: ResultOverlay.Kind
        let kingWhite: Bool
        if let w = outcome.whiteWins {
            if model.setup.mode == .engine {
                kind = w == model.setup.humanWhite ? .win : .loss
                kingWhite = model.setup.humanWhite
            } else {
                kind = .win
                kingWhite = w
            }
        } else {
            kind = .draw
            kingWhite = true
        }
        return ResultOverlay(theme: theme, kind: kind, kingWhite: kingWhite, title: model.resultTitle, detail: outcome.reason,
                             rematch: { start(model.setup) },
                             newGame: { openPage(.newGame(model.setup)) },
                             viewBoard: { withAnimation(.smooth(duration: 0.4)) { resultDismissed = true } },
                             home: onHome,
                             review: { GameStore.archive(model.record); openPage(.review(model.record)) })
    }

    // MARK: Previewing an engine line

    private func togglePreview(_ line: AnalysisModel.Line) {
        if previewLine == line.id { endPreview(); return }
        endPreview()
        let board = GameModel(fen: model.position.fen)
        board.flipped = model.flipped
        preview = board
        previewLine = line.id
        previewTask = Task {
            for uci in line.uci.prefix(6) {
                try? await Task.sleep(for: .milliseconds(750))
                guard !Task.isCancelled, let move = board.legal.first(where: { $0.uci == uci }) else { return }
                withAnimation(.spring(response: 0.42, dampingFraction: 0.84)) { board.play(move) }
            }
            board.stop()
        }
    }

    private func endPreview() {
        previewTask?.cancel()
        previewTask = nil
        preview?.stop()
        withAnimation(.smooth(duration: 0.3)) {
            preview = nil
            previewLine = nil
        }
    }

    /// Engine lines are a study aid: shown in casual games and once a game is over, never during a rated game.
    private var analysisAllowed: Bool { model.setup.casual || model.outcome != nil }

    /// Analysis runs only in book pose and only while the engine opponent isn't thinking,
    /// because both share one engine and a game move must never be cut short.
    private func refreshAnalysis() {
        let wanted = currentPose == .book && analysisAllowed && !model.passing && !model.paused
        if wanted && !model.engineToMove && !model.thinking {
            analysis.analyze(startFEN: model.startFEN, moves: model.uciMoves)
        } else if model.engineToMove || model.thinking {
            analysis.detach()
        } else {
            analysis.stop()
        }
    }

    private static func isOuter(_ pose: Pose) -> Bool { pose == .outerPortrait || pose == .outerLandscape }

    /// Opening the phone: the pieces rise and settle, and in a Hand-off game the board turns
    /// to face whoever is to move.
    private func poseChanged(from old: Pose, to new: Pose) {
        // Closing the phone in a Hand-off game passes the turn: the clocks wait until it opens.
        if !Self.isOuter(old), Self.isOuter(new) {
            if model.setup.usesHandoff { withAnimation(.smooth(duration: 0.3)) { model.beginPass() } }
            return
        }
        guard Self.isOuter(old), !Self.isOuter(new) else { return }
        rise += 1
        if model.passing { model.endPass() }
        guard model.setup.usesHandoff, model.outcome == nil, model.moveCount > 0 else { return }
        let faceMover = !model.position.whiteToMove
        if model.flipped != faceMover {
            withAnimation(.spring(response: 0.6, dampingFraction: 0.85)) { model.flipped = faceMover }
            show("\(model.name(white: model.position.whiteToMove)) to move")
        }
    }

    private struct LayoutKey: Equatable { let pose: Pose; let width: CGFloat; let height: CGFloat }

    private func pose(for size: CGSize) -> Pose {
        // Other iPhones have one screen: they use the outer display's layouts, upright or sideways.
        let inner = DuoDevice.shared.isDuo && max(size.width, size.height) > 800
        if !inner { return size.width > size.height ? .outerLandscape : .outerPortrait }
        if size.width > size.height { return bent ? .book : .open }
        return bent ? .laptop : .table
    }

    // MARK: Placement

    /// Where one player card goes.
    struct CardSpot {
        var center: CGPoint
        var width: CGFloat
        var clock: CGFloat
        var horizontal: Bool
        var rotated = false
    }

    /// Where everything goes in one pose. Hidden parts keep a position so they fade in place.
    struct Placement {
        var boardSize: CGFloat
        var boardCenter: CGPoint
        var fold: BoardView.Fold
        var top: CardSpot
        var bottom: CardSpot
        var title: CGPoint
        var showTitle: Bool
        var moves: CGRect
        var showMoves: Bool
        var strip: CGRect
        var showStrip: Bool
        var tools: CGPoint
        var toolsVertical: Bool
        var toolsLabels = true
        var analysis = CGRect.zero
        var showAnalysis = false
    }

    /// The board is drawn once at this size and scaled, so a size change animates smoothly.
    private static let boardBase: CGFloat = 512

    private func fw(_ s: CGFloat) -> CGFloat { BoardView.frameWidth(for: s) }
    private func outerSize(_ s: CGFloat) -> CGFloat { s + 2 * fw(s) }
    private func lift(_ s: CGFloat) -> CGFloat { max(0, BoardView.overhang(for: s) - fw(s)) }

    /// The largest square area, in steps of 8 points, whose framed board fits the space.
    private func fit(width: CGFloat, height: CGFloat) -> CGFloat {
        var s = floor(min(width, height) / 8) * 8
        while s > 64 && (outerSize(s) > width || outerSize(s) + lift(s) > height) { s -= 8 }
        return s
    }

    private func placement(_ pose: Pose, size: CGSize, foldX: CGFloat?, foldY: CGFloat?, insets: EdgeInsets = EdgeInsets()) -> Placement {
        let W = size.width, H = size.height
        // Side margins: at least 14 points, more where the system needs the edge.
        let L = max(14, insets.leading), R = max(14, insets.trailing)
        switch pose {
        case .open:
            // Columns, left to right: players, board (centred on the fold), moves, toolbar.
            let leftW: CGFloat = 146, movesW: CGFloat = 96
            let toolsX = W - R - 23
            // With the system bar on the right (R includes it), the move list takes the space the toolbar had.
            let movesRight = forcedPose == nil ? W - R - 10 : toolsX - 23 - 14
            let leftEdge = L + leftW + 12
            let cx = foldX ?? (leftEdge + (movesRight - movesW - 12)) / 2
            let half = min(cx - leftEdge, movesRight - movesW - 12 - cx)
            let s = fit(width: 2 * half, height: H - 36)
            let o = outerSize(s)
            let cy = max(18 + lift(s), (H - o) / 2 + lift(s) / 2) + o / 2
            let colX = L + leftW / 2
            let movesX = cx + o / 2 + 12
            return Placement(
                boardSize: s, boardCenter: CGPoint(x: cx, y: cy), fold: foldX == nil ? .none : .vertical,
                top: CardSpot(center: CGPoint(x: colX, y: H / 2 - 58), width: leftW, clock: 32, horizontal: false),
                bottom: CardSpot(center: CGPoint(x: colX, y: H / 2 + 106), width: leftW, clock: 32, horizontal: false),
                title: CGPoint(x: colX + 6, y: 60), showTitle: true,
                moves: CGRect(x: movesX, y: 24, width: movesRight - movesX, height: H - 48), showMoves: true,
                strip: CGRect(x: movesX, y: H - 40, width: movesRight - movesX, height: 20), showStrip: false,
                tools: CGPoint(x: toolsX, y: H / 2), toolsVertical: true)
        case .book:
            let fold = foldX ?? W / 2
            // The right page, less the system bar along its edge.
            let page = W - fold - max(0, R - 14)
            let s = fit(width: page - 28, height: H - 32)
            let o = outerSize(s)
            // The left page is for study: players, the engine's lines, then the moves.
            let colW = fold - 52, cardW = (colW - 12) / 2
            let top = max(24, insets.top + 8)
            var p = Placement(
                boardSize: s, boardCenter: CGPoint(x: fold + page / 2, y: H / 2 + lift(s) / 2), fold: .none,
                top: CardSpot(center: CGPoint(x: 26 + cardW / 2, y: top + 70), width: cardW, clock: 28, horizontal: false),
                bottom: CardSpot(center: CGPoint(x: 26 + cardW + 12 + cardW / 2, y: top + 70), width: cardW, clock: 28, horizontal: false),
                title: CGPoint(x: 26 + 75, y: 40), showTitle: false,
                moves: CGRect(x: 26, y: top + 398, width: colW, height: H - top - 398 - 24), showMoves: true,
                strip: CGRect(x: 26, y: H - 120, width: colW, height: 20), showStrip: false,
                tools: CGPoint(x: 26 + 160, y: H - 56), toolsVertical: false)
            p.analysis = CGRect(x: 26, y: top + 148, width: colW, height: 240)
            p.showAnalysis = true
            return p
        case .table:
            let s = fit(width: W - 40, height: H - 306)
            let o = outerSize(s)
            let cy = foldY ?? H / 2
            let below = cy + o / 2, rest = H - below
            let stackTop = below + (rest - 168) / 2
            return Placement(
                boardSize: s, boardCenter: CGPoint(x: W / 2, y: cy), fold: foldY == nil ? .none : .horizontal,
                top: CardSpot(center: CGPoint(x: W / 2, y: max(66, (cy - o / 2 - lift(s)) / 2 + 6)), width: W - 48, clock: 40, horizontal: true,
                              rotated: model.setup.mode == .twoPlayers && (motion.flat || forcedPose != nil)),
                bottom: CardSpot(center: CGPoint(x: W / 2, y: stackTop + 45), width: W - 48, clock: 40, horizontal: true),
                title: CGPoint(x: 24 + 75, y: 40), showTitle: false,
                moves: CGRect(x: 24, y: below, width: 100, height: 60), showMoves: false,
                strip: CGRect(x: 30, y: stackTop + 80, width: W - 60, height: 20), showStrip: false,
                tools: CGPoint(x: W / 2, y: stackTop + 168 - 32), toolsVertical: false)
        case .laptop:
            let fold = foldY ?? H / 2
            let lower = H - fold
            let barW: CGFloat = 0   // no system bar in this pose
            let s = fit(width: W - 120 - barW, height: lower - 36)
            let o = outerSize(s)
            let cardW = (W - 56 - 14 - barW) / 2
            return Placement(
                boardSize: s, boardCenter: CGPoint(x: 22 + o / 2, y: fold + lower / 2 + lift(s) / 2), fold: .none,
                top: CardSpot(center: CGPoint(x: 28 + cardW / 2, y: fold / 2 + 50), width: cardW, clock: 64, horizontal: false),
                bottom: CardSpot(center: CGPoint(x: 28 + cardW + 14 + cardW / 2, y: fold / 2 + 50), width: cardW, clock: 64, horizontal: false),
                title: CGPoint(x: 28 + 75, y: fold / 2 - 92), showTitle: true,
                moves: CGRect(x: 28, y: fold - 60, width: 100, height: 40), showMoves: false,
                strip: CGRect(x: 28, y: fold - 44, width: W - 56 - barW, height: 20), showStrip: true,
                tools: CGPoint(x: (22 + o + W - barW) / 2, y: fold + lower / 2), toolsVertical: true, toolsLabels: false)
        case .outerPortrait:
            // The outer display keeps its right edge for the system's vertical bar: the Dynamic Island,
            // the status bar and the toolbar. The game's controls live in that toolbar (see systemTools),
            // and the board centres in the space to its left.
            // On other iPhones the bar runs across the top instead, and the board takes the full width.
            let sideBar = DuoDevice.shared.isDuo || forcedPose != nil
            let toolsX = sideBar ? W - 12 - 26 : W + 40
            let s = sideBar ? fit(width: toolsX - 30 - 14 - 10, height: H - 270 - max(0, insets.top - 20))
                            : fit(width: W - 24, height: H - 300 - insets.top - insets.bottom)
            let o = outerSize(s)
            let block = 90 + o + 140
            let boardTop = sideBar ? max(112, insets.top + 96, (H - block) / 2 + 90)
                                   : max(insets.top + 96, insets.top + (H - insets.top - insets.bottom - block) / 2 + 90)
            let x = sideBar ? max(14, (toolsX - 26 - o) / 2) + o / 2 : W / 2
            return Placement(
                boardSize: s, boardCenter: CGPoint(x: x, y: boardTop + o / 2), fold: .none,
                top: CardSpot(center: CGPoint(x: x, y: boardTop - 50), width: o, clock: 24, horizontal: true),
                bottom: CardSpot(center: CGPoint(x: x, y: boardTop + o + 54), width: o, clock: 28, horizontal: true),
                title: CGPoint(x: x, y: 20), showTitle: false,
                moves: CGRect(x: x - o / 2, y: boardTop + o, width: o, height: 60), showMoves: false,
                strip: CGRect(x: x - o / 2 + 6, y: boardTop + o + 110, width: o - 12, height: 22), showStrip: true,
                tools: CGPoint(x: toolsX, y: boardTop + o / 2), toolsVertical: true)
        case .outerLandscape:
            // Tent pose: players and moves in a column on the left, the board centred in the rest,
            // and the system bar on the right.
            let right = W - max(R, 14)
            let px = max(16, L), pw: CGFloat = 170
            let s = fit(width: right - (px + pw + 16) - 12, height: H - 36)
            let o = outerSize(s)
            let bx = (px + pw + 16 + right) / 2
            return Placement(
                boardSize: s, boardCenter: CGPoint(x: bx, y: H / 2 + lift(s) / 2), fold: .none,
                top: CardSpot(center: CGPoint(x: px + pw / 2, y: H / 2 - 104), width: pw, clock: 24, horizontal: false),
                bottom: CardSpot(center: CGPoint(x: px + pw / 2, y: H / 2 + 52), width: pw, clock: 24, horizontal: false),
                title: CGPoint(x: px + 75, y: 20), showTitle: false,
                moves: CGRect(x: px, y: H / 2, width: pw, height: 60), showMoves: false,
                strip: CGRect(x: px, y: H / 2 + 140, width: pw, height: 22), showStrip: true,
                tools: CGPoint(x: W - R - 23, y: H / 2), toolsVertical: true, toolsLabels: false)
        }
    }

    // MARK: Stage

    private var topIsWhite: Bool { model.flipped }

    @ViewBuilder private func stage(_ p: Placement, closed: Bool) -> some View {
        let scale = p.boardSize / Self.boardBase
        let o = outerSize(Self.boardBase) * scale
        BoardView(model: preview ?? model, theme: theme, size: Self.boardBase, fold: p.fold,
                  interactive: preview == nil, rise: rise)
            .scaleEffect(scale)
            .frame(width: o, height: o)
            // While the phone changes hands, or the game is paused, the position is hidden,
            // so nobody thinks on the clock's time.
            .blur(radius: model.passing || model.paused ? 18 : 0)
            .animation(.smooth(duration: 0.35), value: model.passing)
            .animation(.smooth(duration: 0.35), value: model.paused)
            .overlay {
                if preview != nil {
                    VStack {
                        Spacer()
                        Text("Engine line · tap it again to return")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(theme.onMetal)
                            .padding(.horizontal, 14)
                            .frame(height: 30)
                            .background(Capsule().fill(theme.metalGradient))
                            .padding(.bottom, 18)
                    }
                    .allowsHitTesting(false)
                } else if let outcome = model.outcome, resultDismissed {
                    VStack {
                        Spacer()
                        HStack(spacing: 10) {
                            Text("\(model.resultTitle) · \(outcome.reason)")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(theme.text)
                            Button("Rematch") { start(model.setup) }
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(theme.onMetal)
                                .padding(.horizontal, 12)
                                .frame(height: 28)
                                .background(Capsule().fill(theme.metalGradient))
                        }
                        .padding(.leading, 16)
                        .padding(.trailing, 6)
                        .frame(height: 40)
                        .background(Capsule().fill(.ultraThinMaterial).overlay(Capsule().strokeBorder(theme.metal.opacity(0.5))))
                        .padding(.bottom, 16)
                    }
                } else if model.paused {
                    PausedCard(theme: theme) { model.resume() }
                } else if model.passing {
                    HandoffCard(theme: theme, name: model.name(white: model.position.whiteToMove), closed: closed) {
                        withAnimation(.smooth(duration: 0.3)) { model.endPass() }
                    }
                }
            }
            .animation(.smooth(duration: 0.3), value: model.outcome)
            .animation(.smooth(duration: 0.3), value: model.paused)
            .animation(.smooth(duration: 0.3), value: model.passing)
            .position(p.boardCenter)

        card(white: topIsWhite, spot: p.top)
        card(white: !topIsWhite, spot: p.bottom)

        title
            .frame(width: 140, alignment: .leading)
            .position(p.title)
            .opacity(p.showTitle ? 1 : 0)

        AnalysisPanel(theme: theme, analysis: analysis, hiddenReason: analysisAllowed ? nil
                      : "Engine lines stay hidden in a rated game. They appear here when it ends.",
                      finalNote: model.legal.isEmpty
                        ? (model.position.sideInCheck ? "Checkmate. There are no moves left to analyse." : "Stalemate. Neither side can move.")
                        : nil,
                      previewing: previewLine,
                      onPreview: togglePreview)
            .frame(width: max(1, p.analysis.width), height: max(1, p.analysis.height), alignment: .top)
            .position(x: p.analysis.midX, y: p.analysis.midY)
            .opacity(p.showAnalysis ? 1 : 0)
            .allowsHitTesting(p.showAnalysis)

        MoveList(theme: theme, sans: model.sans, compact: p.moves.width < 150)
            .frame(width: p.moves.width, height: p.moves.height)
            .position(x: p.moves.midX, y: p.moves.midY)
            .opacity(p.showMoves ? 1 : 0)
            .allowsHitTesting(p.showMoves)

        MoveStrip(theme: theme, sans: model.sans)
            .frame(width: p.strip.width, alignment: .leading)
            .position(x: p.strip.midX, y: p.strip.midY)
            .opacity(p.showStrip ? 1 : 0)

        // On the outer display the system toolbar carries these instead.
        if !usesSystemToolbar {
            tools(vertical: p.toolsVertical, labels: p.toolsLabels)
                .position(p.tools)
        }
    }

    private func card(white: Bool, spot: CardSpot) -> some View {
        PlayerCard(theme: theme, white: white, name: model.name(white: white), detail: model.detail(white: white),
                   timeText: model.timeText(white: white),
                   active: model.outcome == nil && model.position.whiteToMove == white,
                   engine: model.setup.opponent(white: white),
                   thinking: model.thinking && model.setup.isEngine(white: white),
                   captured: model.captured(byWhite: white), advantage: model.advantage(white: white),
                   clockSize: spot.clock, horizontal: spot.horizontal)
            .frame(width: spot.width)
            .rotationEffect(.degrees(spot.rotated ? 180 : 0))
            .position(spot.center)
    }

    /// The outer display and the inner display open flat use the system's vertical bar on the right.
    /// Whole seconds left on the clock of the side to move, when a person is to move and under ten seconds.
    private var lowTimeSecond: Int? {
        guard model.outcome == nil, !model.paused, !model.setup.time.untimed,
              !model.setup.isEngine(white: model.position.whiteToMove), model.moveCount > 0 else { return nil }
        let left = model.position.whiteToMove ? model.whiteTime : model.blackTime
        return left < 10 ? Int(left.rounded(.up)) : nil
    }

    private var usesSystemToolbar: Bool { forcedPose == nil && Self.systemBar(currentPose) }
    /// Every pose with the phone sideways keeps the system bar on the right, as Duo does; its strip
    /// is the system's whether the bar shows or not, so it might as well hold the controls.
    /// The inner display held upright (flat on a table, or folded like a laptop) keeps the game's own
    /// buttons, since there the system would put its bar across the top instead.
    private static func systemBar(_ pose: Pose) -> Bool { pose != .table && pose != .laptop }

    @ToolbarContentBuilder private var systemTools: some ToolbarContent {
        if onHome != nil {
            ToolbarItem(placement: .navigation) {
                Button { model.pause(); onHome?() } label: { Label("Home", systemImage: "house") }
            }
        }
        if usesSystemToolbar {
        ToolbarItemGroup(placement: .primaryAction) {
            Button {
                withAnimation(.spring(response: 0.34, dampingFraction: 0.82)) { model.undo() }
            } label: { Label("Take back", systemImage: "arrow.counterclockwise") }
            .disabled(!model.canUndo)
            Button {
                withAnimation(.smooth(duration: 0.3)) { model.paused ? model.resume() : model.pause() }
            } label: { Label(model.paused ? "Resume" : "Pause", systemImage: model.paused ? "play.fill" : "pause.fill") }
            .disabled(!(model.outcome == nil && model.moveCount > 0) && !model.paused)
            Button {
                withAnimation(.spring(response: 0.45, dampingFraction: 0.85)) { model.flipped.toggle() }
            } label: { Label("Flip", systemImage: "arrow.up.arrow.down") }
            Menu { moreItems } label: { Label("More", systemImage: "ellipsis") }
        }
        }
    }

    private func tools(vertical: Bool, labels: Bool = true) -> some View {
        let layout = vertical ? AnyLayout(VStackLayout(spacing: labels ? 10 : 14)) : AnyLayout(HStackLayout(spacing: 14))
        return layout {
            // Where the system bar is hidden, Home is one of these buttons.
            if onHome != nil && !usesSystemToolbar { homeButton(labels) }
            undoButton(labels)
            pauseButton(labels)
            flipButton(labels)
            moreButton(labels)
        }
    }

    private func homeButton(_ labels: Bool) -> some View {
        ToolButton(theme: theme, symbol: "house", label: labels ? "Home" : nil, name: "Home") {
            model.pause()
            onHome?()
        }
    }

    private func undoButton(_ labels: Bool) -> some View {
        ToolButton(theme: theme, symbol: "arrow.counterclockwise", label: labels ? "Take back" : nil, name: "Take back") {
            withAnimation(.spring(response: 0.34, dampingFraction: 0.82)) { model.undo() }
        }
        .disabled(!model.canUndo)
        .opacity(model.canUndo ? 1 : 0.4)
    }

    private func pauseButton(_ labels: Bool) -> some View {
        let canPause = model.outcome == nil && model.moveCount > 0
        return ToolButton(theme: theme, symbol: model.paused ? "play.fill" : "pause.fill", accent: model.paused,
                          label: labels ? (model.paused ? "Resume" : "Pause") : nil, name: model.paused ? "Resume" : "Pause") {
            withAnimation(.smooth(duration: 0.3)) { model.paused ? model.resume() : model.pause() }
        }
        .disabled(!canPause && !model.paused)
        .opacity(canPause || model.paused ? 1 : 0.4)
    }

    private func flipButton(_ labels: Bool) -> some View {
        ToolButton(theme: theme, symbol: "arrow.up.arrow.down", label: labels ? "Flip" : nil, name: "Flip") {
            withAnimation(.spring(response: 0.45, dampingFraction: 0.85)) { model.flipped.toggle() }
        }
    }

    @ViewBuilder private var moreItems: some View {
            Button("New game", systemImage: "plus") { openPage(.newGame(model.setup)) }
            Button("Games", systemImage: "books.vertical") { openPage(.games) }
            Button("Settings", systemImage: "gearshape") { openPage(.themes) }
            if model.outcome == nil, model.setup.mode != .watch {
                Divider()
                if model.moveCount > 0 {
                    Button("Offer a draw", systemImage: "equal") {
                        if model.setup.mode == .engine {
                            let name = model.setup.opponent?.name ?? "The engine"
                            if !model.offerDrawToEngine() { show("\(name) declines the draw") }
                        } else {
                            drawOffer = true
                        }
                    }
                    Button("Resign", systemImage: "flag", role: .destructive) { confirmResign = true }
                }
            }
            Divider()
            if recorder.recording {
                Button("Stop Spectator Mode", systemImage: "stop.circle") {
                    let saved = recorder.keepsVideo
                    recorder.stop()
                    show(saved ? "Match video saved" : "Spectator Mode off")
                }
            } else if model.outcome == nil, DuoDevice.shared.isDuo {
                Menu("Spectator Mode", systemImage: "rectangle.on.rectangle") {
                    Button("Board only, no recording", systemImage: "eye") { startSpectator(.front, keepVideo: false) }
                    Button("Record the player (front camera)", systemImage: "person.crop.square") { startSpectator(.front) }
                    Button("Record the room (back camera)", systemImage: "camera") { startSpectator(.back) }
                }
            }
            Divider()
            #if DEBUG
            Button("DuoChess Lab", systemImage: "flask") { showLab = true }
            #endif
    }

    private func moreButton(_ labels: Bool) -> some View {
        Menu {
            moreItems
        } label: {
            ToolButton(theme: theme, symbol: "ellipsis", label: labels ? "More" : nil, name: "More") {}.face
        }
    }

    private var title: some View {
        VStack(alignment: .leading, spacing: 4) {
            DuoWordmark(theme: theme, size: 20)
            Text(model.setup.mode == .watch ? "\(model.name(white: true)) v \(model.name(white: false))"
                 : model.setup.opponent.map { "vs \($0.name)" } ?? "Two players")
                .font(DuoFont.serif(20, italic: true)).foregroundStyle(theme.text)
            Text("\(model.setup.time.category) \(model.setup.time.untimed ? "" : model.setup.time.label)")
                .font(.system(size: 11)).foregroundStyle(theme.muted)
            if let opening = model.opening {
                Text(opening.name)
                    .font(DuoFont.serif(13, italic: true))
                    .foregroundStyle(theme.metal)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .animation(.smooth, value: opening.name)
            }
        }
    }
}

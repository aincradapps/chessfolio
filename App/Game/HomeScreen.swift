import SwiftUI

/// Where the app opens: the 3D set in the theme's room, a way back into the game in progress,
/// and ways to start a new one.
struct HomeScreen: View {
    let theme: DuoTheme
    let current: GameRecord?
    let onContinue: () -> Void
    let onNew: (GameSetup.Mode) -> Void
    let onGames: () -> Void
    let onThemes: () -> Void
    var onRecord: () -> Void = {}
    var onPuzzles: (Bool) -> Void = { _ in }
    /// Starts a game at once with the last settings used.
    var onQuick: () -> Void = {}
    var quick = GameSetup.lastUsed

    @State private var appeared = Snapshots.active

    var body: some View {
        // The outer reader respects the safe area to learn where the Dynamic Island and edges are;
        // the inner one fills the whole display.
        GeometryReader { safe in
            let insets = safe.safeAreaInsets
            GeometryReader { proxy in
                let size = proxy.size
                let wide = size.width > size.height
                ZStack(alignment: .topLeading) {
                    ThemeBackground(theme: theme)
                    if wide {
                        // The set fills the space between the column and the system bar, never under the column.
                        let colW = size.height < 520 ? min(392, size.width * 0.52) : min(392, size.width * 0.44)
                        let lead = size.height < 520 ? max(20, insets.leading + 8) : max(40, insets.leading + 16)
                        let colRight = lead + colW
                        let heroRight = size.width - max(16, insets.trailing + 6)
                        let heroW = min(size.width * 0.58, heroRight - colRight - 8)
                        if size.height < 520 {
                            hero(size, wide: true, width: heroW, x: (colRight + 8 + heroRight) / 2)
                        } else {
                            hero(size, wide: true)
                        }
                        LinearGradient(stops: [
                            .init(color: theme.ground, location: 0),
                            .init(color: theme.ground.opacity(0.92), location: 0.3),
                            .init(color: theme.ground.opacity(0.4), location: 0.5),
                            .init(color: theme.ground.opacity(0), location: 0.66),
                        ], startPoint: .leading, endPoint: .trailing)
                        content(compact: size.height < 520)
                            .frame(width: colW, alignment: .leading)
                            .frame(maxHeight: .infinity)
                            .padding(.leading, size.height < 520 ? max(20, insets.leading + 8) : max(40, insets.leading + 16))
                            .padding(.top, max(28, insets.top + 8))
                            .padding(.bottom, max(28, insets.bottom + 8))
                    } else {
                        // Portrait: the set sits in the flow above the title, below the Dynamic Island,
                        // so nothing overlaps and nothing runs off the top.
                        let top = max(24, insets.top + 10)
                        let bottom = max(20, insets.bottom + 10)
                        let heroH = min((size.width - 24) / 1.656, (size.height - top - bottom) * 0.34)
                        VStack(alignment: .leading, spacing: 6) {
                            heroImage
                                .frame(maxWidth: .infinity)
                                .frame(height: heroH)
                            content(compact: size.height < 760)
                                .padding(.leading, insets.trailing > 40 ? 4 : 12)
                                // Keep clear of the system bar on the right of the outer display.
                                .padding(.trailing, insets.trailing > 40 ? insets.trailing - 18 : 12)
                        }
                        .padding(.horizontal, 12)
                        .padding(.top, top)
                        .padding(.bottom, bottom)
                        .frame(width: size.width, height: size.height, alignment: .top)
                    }
                }
                .frame(width: size.width, height: size.height)
                // If the system bar comes or goes after Home appears, the page glides to its new width.
                .animation(.smooth(duration: 0.4), value: insets.trailing)
            }
            .ignoresSafeArea()
        }
        .onAppear { withAnimation(.spring(response: 1.1, dampingFraction: 0.85)) { appeared = true } }
        // Home always shows the system bar, as the game does, so moving between them never
        // changes the space the page has. On Duo the system puts it on the right.
        .toolbar(Snapshots.active ? .hidden : .visible, for: .navigationBar)
        .toolbarBackground(.hidden, for: .navigationBar)
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button(action: onGames) { Label("Games", systemImage: "books.vertical") }
                Button(action: onThemes) { Label("Settings", systemImage: "gearshape") }
            }
        }
        .tint(theme.metal)
    }

    private var heroImage: some View {
        Image("hero-\(theme.rawValue)")
            .resizable()
            .interpolation(.high)
            .aspectRatio(contentMode: .fit)
            .scaleEffect(appeared ? 1 : 1.06)
            .opacity(appeared ? 1 : 0)
    }

    private func hero(_ size: CGSize, wide: Bool, width w: CGFloat? = nil, x: CGFloat? = nil) -> some View {
        let width = w ?? (wide ? size.width * 0.58 : size.width * 1.02)
        return Image("hero-\(theme.rawValue)")
            .resizable()
            .interpolation(.high)
            .aspectRatio(contentMode: .fit)
            .frame(width: width)
            .position(x: x ?? (wide ? size.width * 0.745 : size.width / 2), y: wide ? size.height * 0.52 : size.height * 0.2)
            .scaleEffect(appeared ? 1 : 1.06)
            .opacity(appeared ? 1 : 0)
    }

    private func content(compact: Bool) -> some View {
        VStack(alignment: .leading, spacing: compact ? 14 : 20) {
            if !compact { Spacer(minLength: 0) }
            VStack(alignment: .leading, spacing: compact ? 8 : 14) {
                if !compact { HStack(spacing: 10) {
                    Rectangle().fill(theme.metal).frame(width: 22, height: 1)
                    Text(DuoDevice.shared.isDuo ? "MADE FOR IPHONE DUO" : "DESIGNED FOR IPHONE DUO").font(DuoFont.label(10.5)).tracking(3).foregroundStyle(theme.metal)
                } }
                DuoWordmark(theme: theme, size: compact ? 52 : 68)
                if !compact {
                    Text(DuoDevice.shared.isDuo
                         ? "A lacquer-and-gold set that opens like a book. Play the engine, play across the table, or study on two pages."
                         : "Play eight engine opponents or a friend, solve puzzles, and review every game with Stockfish.")
                        .font(.system(size: 14))
                        .lineSpacing(3)
                        .foregroundStyle(theme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 0)
            if let current {
                HStack(spacing: 10) {
                    continueCard(current)
                    quickButton(compactStyle: true)
                }
            } else {
                quickButton(compactStyle: false)
            }
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                tile("Play the engine", detail: "Eight opponents") { onNew(.engine) } icon: {
                    PieceIcon(theme: theme, piece: Piece(kind: .knight, white: !theme.isLight), height: 26)
                }
                tile("Two players", detail: "One phone") { onNew(.twoPlayers) } icon: {
                    HStack(spacing: -7) {
                        PieceIcon(theme: theme, piece: Piece(kind: .king, white: true), height: 26)
                        PieceIcon(theme: theme, piece: Piece(kind: .king, white: false), height: 26)
                    }
                }
                tile("Puzzles", detail: "Rating \(Int(PuzzleProgress.load().rating.rounded()))", action: { onPuzzles(false) }) {
                    Image(systemName: "puzzlepiece.extension").font(.system(size: 19, weight: .medium)).foregroundStyle(theme.metal)
                }
                tile("Daily puzzle", detail: PuzzleProgress.load().dailyDoneToday ? "Solved today ✓" : "A new one today", action: { onPuzzles(true) }) {
                    Image(systemName: "calendar").font(.system(size: 19, weight: .medium)).foregroundStyle(theme.metal)
                }
                tile("Record", detail: "Ratings and results", action: onRecord) {
                    Image(systemName: "chart.line.uptrend.xyaxis").font(.system(size: 19, weight: .medium)).foregroundStyle(theme.metal)
                }
                tile("Games", detail: "Your library", action: onGames) {
                    Image(systemName: "books.vertical").font(.system(size: 19, weight: .medium)).foregroundStyle(theme.metal)
                }
            }
            // The theme name never wraps: when space is short, the engine note shortens instead.
            ViewThatFits(in: .horizontal) {
                footer(engineNote: "Stockfish 18 · on device")
                footer(engineNote: "Stockfish 18")
                footer(engineNote: nil)
            }
        }
        .opacity(appeared ? 1 : 0)
        .offset(y: appeared ? 0 : 14)
    }

    private func footer(engineNote: String?) -> some View {
        HStack(spacing: 8) {
            if let engineNote {
                Circle().fill(Color(hex: 0x7FD6A8)).frame(width: 6, height: 6).shadow(color: Color(hex: 0x7FD6A8), radius: 4)
                Text(engineNote).font(.system(size: 11)).foregroundStyle(theme.muted).lineLimit(1).fixedSize()
            }
            Spacer(minLength: 8)
            Button(action: onThemes) {
                Label(theme.name, systemImage: "paintpalette")
                    .font(.system(size: 11.5, weight: .medium))
                    .lineLimit(1)
                    .fixedSize()
                    .foregroundStyle(theme.metal)
                    .padding(.horizontal, 12)
                    .frame(height: 30)
                    .glass(theme, radius: 15)
            }
            .buttonStyle(.plain)
        }
    }

    private var quickDetail: String {
        let who = quick.mode == .engine ? "vs \(quick.opponent?.name ?? "Mira")"
            : quick.mode == .watch ? "\(quick.name(white: true)) v \(quick.name(white: false))" : "Two players"
        let time = quick.time.untimed ? "untimed" : quick.time.label
        return "\(who) · \(time)"
    }

    /// One tap to play with the last settings: a full gold button, or a small one beside Continue.
    @ViewBuilder private func quickButton(compactStyle: Bool) -> some View {
        if compactStyle {
            Button(action: onQuick) {
                VStack(spacing: 1) {
                    Image(systemName: "bolt.fill").font(.system(size: 15, weight: .semibold))
                    Text("Quick").font(.system(size: 10.5, weight: .semibold))
                }
                .foregroundStyle(theme.metal)
                .frame(width: 62, height: 58)
                .glass(theme, radius: 29)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Quick game, \(quickDetail)")
        } else {
            Button(action: onQuick) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Quick game").font(.system(size: 16, weight: .semibold))
                        Text(quickDetail).font(.system(size: 11.5)).opacity(0.75)
                    }
                    Spacer()
                    Image(systemName: "bolt.fill")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(theme.metalLight)
                        .frame(width: 38, height: 38)
                        .background(Circle().fill(theme.onMetal))
                }
                .foregroundStyle(theme.onMetal)
                .padding(.leading, 22)
                .padding(.trailing, 8)
                .frame(height: 58)
                .background(Capsule().fill(theme.metalGradient))
                .shadow(color: theme.metal.opacity(0.35), radius: 18, y: 8)
            }
            .buttonStyle(.plain)
        }
    }

    private func continueCard(_ record: GameRecord) -> some View {
        let opponent = record.setup.mode == .watch ? "Continue \(record.whiteName) v \(record.blackName)"
            : record.setup.opponent.map { "Continue vs \($0.name)" } ?? "Continue two-player game"
        let ply = record.sans.count
        let whiteToMove = ((Position(fen: record.startFEN)?.whiteToMove ?? true) ? 0 : 1) + ply
        let mover = whiteToMove % 2 == 0
        let who = record.setup.mode == .engine ? (mover == record.setup.humanWhite ? "your move" : "\(record.setup.opponent!.name) to move")
            : (mover ? "White to move" : "Black to move")
        let moveText = ply == 0 ? "Not started" : "Move \(ply / 2 + 1)"
        return Button(action: onContinue) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(opponent).font(.system(size: 16, weight: .semibold))
                    Text("\(moveText) · \(who) · \(record.setup.time.label)").font(.system(size: 11.5)).opacity(0.75)
                }
                Spacer()
                Image(systemName: "arrow.right")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(theme.metalLight)
                    .frame(width: 38, height: 38)
                    .background(Circle().fill(theme.onMetal))
            }
            .foregroundStyle(theme.onMetal)
            .padding(.leading, 22)
            .padding(.trailing, 8)
            .frame(height: 58)
            .background(Capsule().fill(theme.metalGradient))
            .shadow(color: theme.metal.opacity(0.35), radius: 18, y: 8)
        }
        .buttonStyle(.plain)
    }

    private func tile<Icon: View>(_ title: String, detail: String, action: @escaping () -> Void, @ViewBuilder icon: () -> Icon) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                icon().frame(width: 30, height: 30)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.system(size: 13.5, weight: .semibold)).foregroundStyle(theme.text).lineLimit(1).minimumScaleFactor(0.85)
                    Text(detail).font(.system(size: 11)).foregroundStyle(theme.muted).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 12)
            .padding(.vertical, 11)
            .glass(theme, radius: 20)
        }
        .buttonStyle(.plain)
    }
}

/// Switches between the home screen and the game, and owns the sheets the home screen opens.
struct RootView: View {
    enum Screen: Equatable {
        case home
        case game(start: GameSetup?)   // nil continues the saved game
    }

    @AppStorage("theme") private var themeName = DuoTheme.midnight.rawValue
    @State private var screen: Screen
    @State private var gameID = UUID()
    @State private var current: GameRecord? = RootView.unfinished()
    @State private var path: [Page] = []
    @State private var restored = false
    @State private var notDuo = false
    @State private var confirmQuick = false
    /// Saved with the scene so the app comes back where it was left.
    @SceneStorage("pages") private var savedPages: Data?
    @SceneStorage("inGame") private var savedInGame = false

    init() {
        let args = ProcessInfo.processInfo.arguments
        _screen = State(initialValue: args.contains("-fen") || args.contains("-snapshots") ? .game(start: nil) : .home)
    }

    private var theme: DuoTheme { DuoTheme(rawValue: themeName) ?? .midnight }

    private static func unfinished() -> GameRecord? {
        guard let record = GameStore.loadCurrent(), record.result == nil else { return nil }
        return record
    }

    var body: some View {
        NavigationStack(path: $path) {
            root
                .navigationDestination(for: Page.self) { page in
                    destination(page)
                        .toolbar(.hidden, for: .navigationBar)
                }
        }
        .environment(\.openPage) { path.append($0) }
        .background {
            // DuoChess is made for iPhone Duo. A phone that reports no hinge, and whose screen
            // matches neither Duo display, gets a short explanation instead of the game.
            GeometryReader { proxy in
                Color.clear
                    // Lets DuoDevice notice the hinge early; every iPhone plays now, Duo just gets more.
                    .onHingeAngle { _ in }
            }
            .ignoresSafeArea()
        }
        .preferredColorScheme(theme.colorScheme)
        .onAppear(perform: restore)
        .alert("Start a quick game?", isPresented: $confirmQuick) {
            Button("Start") { startGame(GameSetup.lastUsed) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Your game in progress is kept in Games as unfinished.")
        }
        .onOpenURL { url in if let route = Route(url: url) { handle(route) } }
        .onChange(of: Router.shared.pending) { _, route in
            guard let route else { return }
            Router.shared.pending = nil
            handle(route)
        }
        .onChange(of: path) { _, pages in savedPages = try? JSONEncoder().encode(pages) }
        .onChange(of: screen) { _, s in savedInGame = s != .home }
        // The build helper's automatic tests start from here, whichever screen is showing.
        .task {
            ReviewStore.purge()
            // Test hook: go from the game to Home on its own, to film the transition.
            if ProcessInfo.processInfo.arguments.contains("-autohome") {
                try? await Task.sleep(for: .seconds(4))
                current = RootView.unfinished()
                go(.home)
            }
            #if DEBUG
            await AutoRun.start()
            #endif
        }
    }

    @ViewBuilder private var root: some View {
        ZStack {
            // One room behind every screen, so a change of screen never shows an edge.
            ThemeBackground(theme: theme).ignoresSafeArea().zIndex(0)
            if notDuo {
                NotDuoView(theme: theme).toolbar(.hidden, for: .navigationBar)
            } else {
            switch screen {
            case .home:
                HomeScreen(theme: theme, current: current,
                           onContinue: { go(.game(start: nil)) },
                           onNew: { mode in
                               var setup = current?.setup ?? GameSetup()
                               setup.mode = mode
                               path.append(.newGame(setup))
                           },
                           onGames: { path.append(.games) },
                           onThemes: { path.append(.themes) },
                           onRecord: { path.append(.record) },
                           onPuzzles: { daily in path.append(.puzzles(daily: daily)) },
                           onQuick: {
                               if current != nil { confirmQuick = true } else { startGame(GameSetup.lastUsed) }
                           })
                    .transition(.opacity)
                    // Explicit order: a screen fading out must stay above the background, not drop behind it.
                    .zIndex(1)
            case .game(let start):
                GameView(start: start, onHome: {
                    current = RootView.unfinished()
                    go(.home)
                })
                .id(gameID)
                .transition(.opacity)
                .zIndex(1)
            }
            }
        }
    }

    @ViewBuilder private func destination(_ page: Page) -> some View {
        switch page {
        case .games:
            GamesView(theme: theme, onPlayFEN: { fen in
                var setup = GameSetup(mode: .twoPlayers)
                setup.startFEN = fen
                startGame(setup)
            })
        case .record:
            RecordView(theme: theme)
        case .puzzles(let daily):
            PuzzleView(theme: theme, daily: daily)
        case .newGame(let setup):
            NewGameView(theme: theme, initial: setup) { chosen in startGame(chosen) }
        case .review(let record):
            ReviewView(theme: theme, record: record)
        case .themes:
            ThemePickerView(selection: $themeName)
        case .licences:
            LicencesView(theme: theme)
        case .matchVideo(let record, let ply):
            MatchVideoView(theme: theme, record: record, startPly: ply)
        }
    }

    /// Siri, Shortcuts and widget taps arrive here.
    private func handle(_ route: Route) {
        restored = true
        var t = Transaction()
        t.disablesAnimations = true
        switch route {
        case .continueGame:
            withTransaction(t) { path.removeAll() }
            if RootView.unfinished() != nil, screen == .home { go(.game(start: nil)) }
        case .newGame(let opponent):
            var setup = current?.setup ?? GameSetup()
            setup.mode = .engine
            if let opponent { setup.opponentLevel = opponent }
            withTransaction(t) { path = [.newGame(setup)] }
        case .puzzles: withTransaction(t) { path = [.puzzles(daily: false)] }
        case .dailyPuzzle: withTransaction(t) { path = [.puzzles(daily: true)] }
        case .games: withTransaction(t) { path = [.games] }
        case .record: withTransaction(t) { path = [.record] }
        }
    }

    private func startGame(_ setup: GameSetup) {
        GameSetup.lastUsed = setup
        // A game left unfinished goes to the library rather than being lost.
        if let unfinished = RootView.unfinished() { GameStore.archive(unfinished) }
        var t = Transaction()
        t.disablesAnimations = true
        withTransaction(t) { path.removeAll() }
        GameStore.clearCurrent()
        gameID = UUID()
        go(.game(start: setup))
    }

    /// Puts back the page and screen that were showing when the app was last left.
    private func restore() {
        if let route = Router.shared.pending { Router.shared.pending = nil; handle(route); return }
        guard !restored else { return }
        restored = true
        #if DEBUG
        // Store screenshots: open a page directly.
        let args = ProcessInfo.processInfo.arguments
        if let i = args.firstIndex(of: "-page"), i + 1 < args.count {
            let which = args[i + 1]
            Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(600))
            switch which {
            case "puzzles": path = [.puzzles(daily: false)]
            case "daily": path = [.puzzles(daily: true)]
            case "record": EngineSelfTest.archiveSamples(); path = [.record]
            case "games": EngineSelfTest.archiveSamples(); path = [.games]
            case "review":
                let pgn = "[White \"You\"]\n[Black \"Mira\"]\n[Result \"1-0\"]\n\n1. e4 e5 2. Nf3 Nc6 3. Bb5 a6 4. Ba4 Nf6 5. O-O Be7 6. Re1 b5 7. Bb3 d6 8. c3 O-O 9. h3 Na5 10. Bc2 c5 11. d4 Qc7 12. Nbd2 cxd4 13. cxd4 Nc6 14. Nb3 a5 15. Be3 a4 16. Nbd2 Bd7 17. Rc1 Qb7 18. Qe2 Rfe8 19. dxe5 dxe5 20. Nf1 Bf8 21. Ng3 g6 22. Bb1 Bxh3 23. gxh3 Qd7 24. Kh2 Qxh3+ 25. Kg1 1-0"
                if let g = PGN.parse(pgn).first, var r = PGN.record(from: g) { r.setup.mode = .engine; r.setup.humanWhite = true; r.setup.opponentLevel = 3; r.imported = nil; path = [.review(r)] }
            case "themes": path = [.themes]
            case "newgame": path = [.newGame(GameSetup())]
            default: break
            }
            }
            return
        }
        #endif
        if ProcessInfo.processInfo.arguments.contains("-themespage") { path = [.themes]; return }
        if ProcessInfo.processInfo.arguments.contains("-samplegames") {
            EngineSelfTest.archiveSamples()
            path = [.games]
            return
        }
        if ProcessInfo.processInfo.arguments.contains("-snapshots") || ProcessInfo.processInfo.arguments.contains("-autorun") { return }
        // Swiped away in the app switcher (or a first launch): always start on Home.
        if AppDelegate.freshStart {
            savedPages = nil
            savedInGame = false
            return
        }
        if savedInGame, screen == .home, RootView.unfinished() != nil { screen = .game(start: nil) }
        if let data = savedPages, let pages = try? JSONDecoder().decode([Page].self, from: data) { path = pages }
    }

    private func go(_ next: Screen) {
        withAnimation(.smooth(duration: 0.5)) { screen = next }
    }
}

extension GameSetup: Identifiable {
    var id: String { "\(mode.rawValue)-\(opponentLevel)-\(humanWhite)-\(time.label)-\(casual)-\(premoves)-\(whiteName ?? "")-\(blackName ?? "")" }
}

/// Shown on any phone without a hinge.
struct NotDuoView: View {
    let theme: DuoTheme

    var body: some View {
        ZStack {
            ThemeBackground(theme: theme)
            VStack(spacing: 18) {
                Image("hero-\(theme.rawValue)")
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(maxWidth: 360)
                DuoWordmark(theme: theme, size: 48)
                Text("MADE FOR IPHONE DUO").font(DuoFont.label(11)).tracking(3).foregroundStyle(theme.metal)
                Text("ChessFolio is designed around the fold: the board opens like a travel chess set. It needs an iPhone Duo.")
                    .font(.system(size: 14))
                    .foregroundStyle(theme.muted)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 320)
            }
            .padding(28)
        }
        .preferredColorScheme(theme.colorScheme)
    }
}

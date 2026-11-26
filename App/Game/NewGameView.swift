import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// Choose an opponent, your colour, the time control and the house rules, then start.
struct NewGameView: View {
    enum Side: String, CaseIterable { case white, random, black }

    let theme: DuoTheme
    let onStart: (GameSetup) -> Void

    @State private var setup: GameSetup
    @State private var side: Side
    @State private var custom: Bool
    @Environment(\.dismiss) private var dismiss

    init(theme: DuoTheme, initial: GameSetup, onStart: @escaping (GameSetup) -> Void) {
        self.theme = theme
        self.onStart = onStart
        _setup = State(initialValue: initial)
        _side = State(initialValue: initial.humanWhite ? .white : .black)
        _custom = State(initialValue: !TimeControl.presets.contains(initial.time))
    }

    var body: some View {
        ZStack {
            ThemeBackground(theme: theme)
            if Snapshots.active {
                form
            } else {
                // The Start button stays in reach at the bottom, so there's no need to scroll to it.
                ScrollView { form }
                    .safeAreaInset(edge: .bottom) {
                        startButton
                            .frame(maxWidth: 672)
                            .padding(.horizontal, 24)
                            .padding(.top, 10)
                            .padding(.bottom, 8)
                            .frame(maxWidth: .infinity)
                            .background(LinearGradient(colors: [theme.ground.opacity(0), theme.ground.opacity(0.92), theme.ground],
                                                       startPoint: .top, endPoint: .bottom).ignoresSafeArea())
                    }
            }
        }
        .preferredColorScheme(theme.colorScheme)
        .animation(.smooth(duration: 0.3), value: setup)
        .animation(.smooth(duration: 0.3), value: custom)
    }

    private var form: some View {
                VStack(alignment: .leading, spacing: 26) {
                    header
                    modePicker
                    if setup.mode == .twoPlayers {
                        section("Players") { players }
                    }
                    if setup.mode == .engine {
                        section("Opponent") { opponents }
                        section("Your pieces") { sidePicker }
                    }
                    if setup.mode == .watch {
                        section("White") { levelPicker(white: true) }
                        section("Black") { levelPicker(white: false) }
                    }
                    section("Time control") { timePicker }
                    if setup.mode != .watch { section("House rules") { rules } }
                    if Snapshots.active { startButton }
                }
                .padding(24)
                .frame(maxWidth: 720)
                .frame(maxWidth: .infinity)
    }

    // MARK: Sections

    private var header: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 2) {
                Text("NEW GAME").font(DuoFont.label()).tracking(2.4).foregroundStyle(theme.muted)
                Text("Set up the board").font(DuoFont.serif(34)).foregroundStyle(theme.text)
            }
            Spacer()
            Button { dismiss() } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(theme.text)
                    .frame(width: 36, height: 36)
                    .glass(theme, radius: 18)
            }
            .buttonStyle(.plain)
        }
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title.uppercased()).font(DuoFont.label()).tracking(2.2).foregroundStyle(theme.muted)
            content()
        }
    }

    private var modePicker: some View {
        HStack(spacing: 0) {
            modeButton("Engine", symbol: "cpu", mode: .engine)
            modeButton("Two players", symbol: "person.2", mode: .twoPlayers)
            modeButton("Watch", symbol: "eye", mode: .watch)
        }
        .padding(4)
        .glass(theme, radius: 26)
    }

    private func modeButton(_ title: String, symbol: String, mode: GameSetup.Mode) -> some View {
        let chosen = setup.mode == mode
        return Button { setup.mode = mode } label: {
            Label(title, systemImage: symbol)
                .font(.system(size: 14.5, weight: .semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .foregroundStyle(chosen ? theme.onMetal : theme.text)
                .frame(maxWidth: .infinity)
                .frame(height: 44)
                .background { if chosen { Capsule().fill(theme.metalGradient) } }
        }
        .buttonStyle(.plain)
    }

    private var opponents: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12)], spacing: 12) {
            ForEach(Opponent.all) { opponent in
                let chosen = setup.opponentLevel == opponent.id
                Button { setup.opponentLevel = opponent.id } label: {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 10) {
                            Text(opponent.initial)
                                .font(DuoFont.serif(20))
                                .foregroundStyle(chosen ? theme.onMetal : theme.metal)
                                .frame(width: 38, height: 38)
                                .background {
                                    Circle().fill(chosen ? AnyShapeStyle(theme.metalGradient) : AnyShapeStyle(theme.panel))
                                        .overlay(Circle().strokeBorder(theme.metal.opacity(0.5), lineWidth: 1))
                                }
                            VStack(alignment: .leading, spacing: 1) {
                                Text(opponent.name).font(DuoFont.serif(20)).foregroundStyle(theme.text)
                                Text(opponent.ratingText).font(.system(size: 11, weight: .semibold).monospacedDigit())
                                    .foregroundStyle(chosen ? theme.metal : theme.muted)
                            }
                        }
                        Text(opponent.blurb)
                            .font(.system(size: 11.5))
                            .foregroundStyle(theme.muted)
                            .lineLimit(3, reservesSpace: true)
                            .multilineTextAlignment(.leading)
                        strengthBar(opponent.id)
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .glass(theme, radius: 20, active: chosen)
                }
                .buttonStyle(.plain)
            }
        }
    }

    /// Engine against engine: a compact row of the eight opponents for each side.
    private func levelPicker(white: Bool) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(Opponent.all) { opponent in
                    let chosen = (white ? (setup.whiteLevel ?? 3) : setup.opponentLevel) == opponent.id
                    Button {
                        if white { setup.whiteLevel = opponent.id } else { setup.opponentLevel = opponent.id }
                    } label: {
                        VStack(spacing: 2) {
                            Text(opponent.name).font(DuoFont.serif(17))
                                .foregroundStyle(chosen ? theme.onMetal : theme.text)
                            Text(opponent.ratingText).font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                                .foregroundStyle(chosen ? theme.onMetal.opacity(0.8) : theme.muted)
                        }
                        .padding(.horizontal, 14)
                        .frame(height: 52)
                        .background {
                            if chosen { Capsule().fill(theme.metalGradient) }
                            else { Capsule().fill(theme.panel).overlay(Capsule().strokeBorder(theme.panelStroke)) }
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func strengthBar(_ level: Int) -> some View {
        HStack(spacing: 3) {
            ForEach(1...8, id: \.self) { i in
                Capsule()
                    .fill(i <= level ? AnyShapeStyle(theme.metalGradient) : AnyShapeStyle(theme.muted.opacity(0.2)))
                    .frame(height: 3)
            }
        }
    }

    private var sidePicker: some View {
        HStack(spacing: 12) {
            ForEach(Side.allCases, id: \.self) { s in
                let chosen = side == s
                Button { side = s } label: {
                    VStack(spacing: 8) {
                        HStack(spacing: -6) {
                            if s != .black { PieceIcon(theme: theme, piece: Piece(kind: .king, white: true), height: 34) }
                            if s != .white { PieceIcon(theme: theme, piece: Piece(kind: .king, white: false), height: 34) }
                        }
                        Text(s == .random ? "Random" : s == .white ? "White" : "Black")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(chosen ? theme.metal : theme.text)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .glass(theme, radius: 20, active: chosen)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var timePicker: some View {
        VStack(alignment: .leading, spacing: 12) {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 10)], spacing: 10) {
                ForEach(TimeControl.presets, id: \.self) { tc in
                    chip(top: tc.untimed ? "∞" : tc.label, bottom: tc.category, chosen: !custom && setup.time == tc) {
                        custom = false
                        setup.time = tc
                    }
                }
                chip(top: "Custom", bottom: custom ? setup.time.label : "Your own", chosen: custom) {
                    custom = true
                    if setup.time.untimed { setup.time = TimeControl(minutes: 10, increment: 5) }
                }
            }
            if custom {
                VStack(spacing: 4) {
                    stepper("Minutes each", value: $setup.time.minutes, range: 1...180, step: 1)
                    stepper("Increment per move", value: $setup.time.increment, range: 0...60, step: 1, unit: "s")
                    stepper("Delay per move", value: $setup.time.delay, range: 0...30, step: 1, unit: "s")
                }
                .padding(14)
                .glass(theme, radius: 20)
            }
        }
    }

    private func chip(top: String, bottom: String, chosen: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Text(top).font(.system(size: 17, weight: .semibold).monospacedDigit())
                    .foregroundStyle(chosen ? theme.metal : theme.text)
                Text(bottom.uppercased()).font(DuoFont.label(9)).tracking(1.4).foregroundStyle(theme.muted)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .glass(theme, radius: 18, active: chosen)
        }
        .buttonStyle(.plain)
    }

    private func stepper(_ title: String, value: Binding<Double>, range: ClosedRange<Double>, step: Double, unit: String = "") -> some View {
        HStack {
            Text(title).font(.system(size: 14, weight: .medium)).foregroundStyle(theme.text)
            Spacer()
            Text("\(Int(value.wrappedValue))\(unit)")
                .font(.system(size: 15, weight: .semibold).monospacedDigit())
                .foregroundStyle(theme.metal)
                .frame(minWidth: 40, alignment: .trailing)
            Stepper("", value: value, in: range, step: step).labelsHidden()
        }
    }

    private var rules: some View {
        VStack(spacing: 4) {
            Toggle(isOn: $setup.casual) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Casual game").font(.system(size: 14, weight: .medium)).foregroundStyle(theme.text)
                    Text(setup.mode == .engine ? "Takebacks allowed. Casual games don't change your rating." : "Takebacks allowed")
                        .font(.system(size: 11.5)).foregroundStyle(theme.muted)
                }
            }
            if setup.mode == .twoPlayers {
                Divider().overlay(theme.panelStroke)
                Toggle(isOn: Binding(get: { setup.handoff ?? true }, set: { setup.handoff = $0 })) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Hand-off").font(.system(size: 14, weight: .medium)).foregroundStyle(theme.text)
                        Text(DuoDevice.shared.isDuo ? "Close the phone after your move and pass it over. It opens turned to the other player."
                             : "After your move the board hides. Pass the phone over and tap to reveal it for the other player.")
                            .font(.system(size: 11.5)).foregroundStyle(theme.muted)
                    }
                }
            }
            if setup.mode == .engine {
                Divider().overlay(theme.panelStroke)
                Toggle(isOn: $setup.premoves) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Premoves").font(.system(size: 14, weight: .medium)).foregroundStyle(theme.text)
                        Text("Queue your next move while the engine thinks")
                            .font(.system(size: 11.5)).foregroundStyle(theme.muted)
                    }
                }
            }
        }
        .tint(theme.metal)
        .padding(14)
        .glass(theme, radius: 20)
    }

    /// Names are optional; with them, the Record page keeps a head-to-head score.
    private var players: some View {
        VStack(spacing: 10) {
            nameField(white: true)
            nameField(white: false)
            let recent = Self.recentNames(excluding: [setup.whiteName ?? "", setup.blackName ?? ""])
            if !recent.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(recent, id: \.self) { name in
                            Button {
                                if (setup.whiteName ?? "").isEmpty { setup.whiteName = name } else { setup.blackName = name }
                            } label: {
                                Text(name).font(.system(size: 13, weight: .medium)).foregroundStyle(theme.text)
                                    .padding(.horizontal, 14).frame(height: 32).glass(theme, radius: 16)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }

    private func nameField(white: Bool) -> some View {
        HStack(spacing: 12) {
            PieceIcon(theme: theme, piece: Piece(kind: .king, white: white), height: 28)
            TextField(white ? "White player" : "Black player",
                      text: Binding(get: { (white ? setup.whiteName : setup.blackName) ?? "" },
                                    set: { if white { setup.whiteName = $0 } else { setup.blackName = $0 } }))
                .font(DuoFont.serif(20))
                .foregroundStyle(theme.text)
                .textInputAutocapitalization(.words)
                .autocorrectionDisabled()
        }
        .padding(.horizontal, 14)
        .frame(height: 52)
        .glass(theme, radius: 18)
    }

    private static func recentNames(excluding: [String]) -> [String] {
        var seen: [String] = []
        for game in GameStore.all() where game.setup.mode == .twoPlayers {
            for name in [game.setup.whiteName, game.setup.blackName].compactMap({ $0?.trimmingCharacters(in: .whitespaces) })
            where !name.isEmpty && !seen.contains(name) && !excluding.contains(name) {
                seen.append(name)
            }
        }
        return Array(seen.prefix(8))
    }

    private var startButton: some View {
        Button {
            var final = setup
            switch side {
            case .white: final.humanWhite = true
            case .black: final.humanWhite = false
            case .random: final.humanWhite = Bool.random()
            }
            onStart(final)
        } label: {
            Text("Start game")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(theme.onMetal)
                .frame(maxWidth: .infinity)
                .frame(height: 54)
                .background(Capsule().fill(theme.metalGradient))
                .shadow(color: theme.metal.opacity(0.35), radius: 16, y: 8)
        }
        .buttonStyle(.plain)
        .padding(.top, 4)
    }
}

/// The library: every finished game, newest first. Search it, review a game, share it as PGN,
/// or bring games in from a PGN file. A FEN position can start a new game.
struct GamesView: View {
    let theme: DuoTheme
    var onPlayFEN: ((String) -> Void)? = nil

    @State private var games: [GameRecord] = GameStore.all()
    @State private var query = ""
    @State private var keepReviews = ReviewStore.keep
    @State private var reviewing: GameRecord?
    @State private var importing = false
    @State private var askFEN = false
    @State private var fenText = ""
    @State private var notice: String?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openPage) private var openPage
    @State private var compact = false

    private var shown: [GameRecord] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty else { return games }
        return games.filter { g in
            [g.whiteName, g.blackName, g.opening ?? "", g.result ?? "", g.termination ?? "", g.event ?? "",
             g.setup.time.category, g.date.formatted(date: .abbreviated, time: .omitted)]
                .contains { $0.lowercased().contains(q) }
        }
    }

    var body: some View {
        ZStack {
            ThemeBackground(theme: theme)
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("LIBRARY").font(DuoFont.label()).tracking(2.4).foregroundStyle(theme.muted)
                        Text("Your games").font(DuoFont.serif(34)).foregroundStyle(theme.text)
                    }
                    Spacer()
                    Menu {
                        Button("Import a PGN file", systemImage: "doc") { importing = true }
                        Button("Paste PGN", systemImage: "doc.on.clipboard") { importText(UIPasteboard.general.string ?? "") }
                        if onPlayFEN != nil {
                            Button("Set up a position (FEN)", systemImage: "square.grid.3x3") { fenText = UIPasteboard.general.string ?? ""; askFEN = true }
                        }
                        Divider()
                        Picker(selection: Binding(get: { keepReviews }, set: { keepReviews = $0; ReviewStore.keep = $0 })) {
                            ForEach(ReviewStore.Keep.allCases) { Text($0.label).tag($0) }
                        } label: {
                            Label("Keep reviews for", systemImage: "clock.arrow.circlepath")
                        }
                        .pickerStyle(.menu)
                    } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(theme.metal)
                            .frame(width: 36, height: 36)
                            .glass(theme, radius: 18)
                    }
                    Button { dismiss() } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(theme.text)
                            .frame(width: 36, height: 36)
                            .glass(theme, radius: 18)
                    }
                    .buttonStyle(.plain)
                }
                HStack(spacing: 10) {
                    Image(systemName: "magnifyingglass").foregroundStyle(theme.muted)
                    TextField("Search by player, opening, result or date", text: $query)
                        .font(.system(size: 14))
                        .foregroundStyle(theme.text)
                        .autocorrectionDisabled()
                }
                .padding(.horizontal, 14)
                .frame(height: 42)
                .glass(theme, radius: 21)
                if let notice {
                    Text(notice).font(.system(size: 12.5, weight: .medium)).foregroundStyle(theme.metal)
                }
                if shown.isEmpty {
                    Spacer()
                    Text(games.isEmpty ? "Finished games appear here." : "No games match.")
                        .font(DuoFont.serif(20, italic: true))
                        .foregroundStyle(theme.muted)
                        .frame(maxWidth: .infinity)
                    Spacer()
                } else {
                    List {
                        ForEach(shown) { game in
                            row(game)
                                .listRowBackground(Color.clear)
                                .listRowSeparator(.hidden)
                                .listRowInsets(EdgeInsets(top: 5, leading: 0, bottom: 5, trailing: 0))
                        }
                        .onDelete { offsets in
                            let doomed = offsets.map { shown[$0] }
                            for g in doomed { GameStore.delete(g); ReviewStore.delete(g.id); RecordingStore.delete(g.id) }
                            games.removeAll { g in doomed.contains { $0.id == g.id } }
                        }
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                }
            }
            .padding(24)
            .onGeometryChange(for: Bool.self) { $0.size.width < 560 } action: { compact = $0 }
        }
        .preferredColorScheme(theme.colorScheme)
        .onAppear { games = GameStore.all() }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.plainText, .data], allowsMultipleSelection: true) { result in
            guard case .success(let urls) = result else { return }
            var text = ""
            for url in urls {
                let ok = url.startAccessingSecurityScopedResource()
                defer { if ok { url.stopAccessingSecurityScopedResource() } }
                text += ((try? String(contentsOf: url, encoding: .utf8)) ?? (try? String(contentsOf: url, encoding: .isoLatin1)) ?? "") + "\n\n"
            }
            importText(text)
        }
        .alert("Set up a position", isPresented: $askFEN) {
            TextField("FEN", text: $fenText)
            Button("Play from here") {
                let fen = fenText.trimmingCharacters(in: .whitespacesAndNewlines)
                if Position(fen: fen) != nil, !(Position(fen: fen)!.legalMoves().isEmpty) {
                    dismiss()
                    onPlayFEN?(fen)
                } else {
                    notice = "That FEN isn't a playable position."
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Paste a FEN to start a two-player game from that position.")
        }
    }

    private func importText(_ text: String) {
        let parsed = PGN.parse(text).compactMap(PGN.record(from:))
        for record in parsed { GameStore.archive(record) }
        games = GameStore.all()
        notice = parsed.isEmpty ? "No games found to import." : "Imported \(parsed.count) game\(parsed.count == 1 ? "" : "s")."
    }

    /// How the game went, for the colour of its row: from your side against the engine,
    /// otherwise by which colour won.
    private enum Outcome { case won, lost, whiteWon, blackWon, drawn, unfinished }

    private func outcome(_ game: GameRecord) -> Outcome {
        guard let r = game.result else { return .unfinished }
        if r == "1/2-1/2" { return .drawn }
        let whiteWon = r == "1-0"
        if game.setup.mode == .engine, game.imported != true {
            return whiteWon == game.setup.humanWhite ? .won : .lost
        }
        return whiteWon ? .whiteWon : .blackWon
    }

    private func accent(_ o: Outcome) -> Color {
        switch o {
        case .won: Color(hex: 0x6FCF97)
        case .lost: Color(hex: 0xE57373)
        case .whiteWon: Color(hex: 0xF3EBDD)
        case .blackWon: Color(hex: 0x3A3A44)
        case .drawn: theme.metal
        case .unfinished: theme.faint
        }
    }

    private func outcomeLabel(_ o: Outcome) -> String {
        switch o {
        case .won: "Won"
        case .lost: "Lost"
        case .whiteWon: "White won"
        case .blackWon: "Black won"
        case .drawn: "Draw"
        case .unfinished: "Unfinished"
        }
    }

    @ViewBuilder private func row(_ game: GameRecord) -> some View {
        if compact { compactRow(game) } else { wideRow(game) }
    }

    private func resultPill(_ game: GameRecord, _ o: Outcome) -> some View {
        let colour = accent(o)
        return Text(game.result ?? "*")
            .font(.system(size: 14, weight: .semibold).monospacedDigit())
            .foregroundStyle(o == .whiteWon ? Color(hex: 0x1A1A1F) : theme.text)
            .padding(.horizontal, 11)
            .frame(height: 28)
            .background(Capsule().fill(o == .whiteWon ? colour : colour.opacity(o == .blackWon ? 1 : 0.18)))
            .overlay(Capsule().strokeBorder(colour.opacity(o == .blackWon ? 0 : 0.6), lineWidth: 1))
    }

    /// Action buttons sit to the right of the row, apart from the info marks inside it.
    private func actions(_ game: GameRecord) -> some View {
        let layout = compact ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
        return layout {
            if RecordingStore.has(game.id) {
                Button { openPage(.matchVideo(game, ply: 0)) } label: {
                    Image(systemName: "video")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(theme.metal)
                        .frame(width: 36, height: 36)
                        .glass(theme, radius: 18)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Match video")
            }
            shareButton(game)
        }
    }

    private func shareButton(_ game: GameRecord) -> some View {
        ShareLink(item: PGNFile(record: game), preview: SharePreview(PGNFile(record: game).fileName, image: Image(systemName: "doc.text"))) {
            Image(systemName: "square.and.arrow.up")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(theme.metal)
                .frame(width: 36, height: 36)
                .glass(theme, radius: 18)
        }
        .buttonStyle(.borderless)
    }

    /// The outer display: names and result on top, the details below with room to breathe.
    private func compactRow(_ game: GameRecord) -> some View {
        let o = outcome(game)
        let colour = accent(o)
        let date = game.date.formatted(.dateTime.day().month(.abbreviated).hour().minute())
        let rest = (["\(game.setup.time.label)", "\((game.sans.count + 1) / 2) moves"] + [game.termination].compactMap { $0 }).joined(separator: "  ·  ")
        return HStack(alignment: .center, spacing: 10) {
            Button { openPage(.review(game)) } label: {
                HStack(spacing: 12) {
                    Capsule().fill(colour).frame(width: 4).frame(maxHeight: .infinity)
                        .overlay(Capsule().strokeBorder(.white.opacity(o == .blackWon ? 0.25 : 0), lineWidth: 0.5))
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 8) {
                            Text("\(game.whiteName)  ·  \(game.blackName)")
                                .font(DuoFont.serif(19)).foregroundStyle(theme.text).lineLimit(1).minimumScaleFactor(0.8)
                            Spacer(minLength: 4)
                            resultPill(game, o)
                        }
                        HStack(spacing: 8) {
                            if let opening = game.opening {
                                Text(opening).font(DuoFont.serif(14, italic: true)).foregroundStyle(theme.metal).lineLimit(1)
                            }
                            Spacer(minLength: 4)
                            if ReviewStore.has(game) {
                                Image(systemName: "checkmark.seal").font(.system(size: 12, weight: .medium)).foregroundStyle(theme.metal)
                            }
                            Text(outcomeLabel(o)).font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(o == .won || o == .lost ? colour : theme.muted).fixedSize()
                        }
                        Text(date).font(.system(size: 11.5)).foregroundStyle(theme.muted).lineLimit(1)
                        Text(rest).font(.system(size: 11.5)).foregroundStyle(theme.muted).lineLimit(1).minimumScaleFactor(0.85)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            actions(game)
        }
        .padding(.vertical, 12)
        .padding(.leading, 12)
        .padding(.trailing, 12)
        .glass(theme, radius: 22)
    }

    private func wideRow(_ game: GameRecord) -> some View {
        let o = outcome(game)
        let colour = accent(o)
        return HStack(spacing: 12) {
            Button { openPage(.review(game)) } label: {
                HStack(spacing: 14) {
                    Capsule().fill(colour).frame(width: 4).frame(maxHeight: .infinity)
                        .overlay(Capsule().strokeBorder(.white.opacity(o == .blackWon ? 0.25 : 0), lineWidth: 0.5))
                    VStack(alignment: .leading, spacing: 4) {
                        Text("\(game.whiteName)  ·  \(game.blackName)")
                            .font(DuoFont.serif(20)).foregroundStyle(theme.text).lineLimit(1)
                        if let opening = game.opening {
                            Text(opening).font(DuoFont.serif(14, italic: true)).foregroundStyle(theme.metal).lineLimit(1)
                        }
                        details(game)
                    }
                    Spacer(minLength: 4)
                    if ReviewStore.has(game) {
                        Image(systemName: "checkmark.seal")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(theme.metal)
                            .accessibilityLabel("Reviewed")
                    }
                    VStack(alignment: .trailing, spacing: 3) {
                        Text(game.result ?? "*")
                            .font(.system(size: 15, weight: .semibold).monospacedDigit())
                            .foregroundStyle(o == .whiteWon ? Color(hex: 0x1A1A1F) : theme.text)
                            .padding(.horizontal, 12)
                            .frame(height: 30)
                            .background(Capsule().fill(o == .whiteWon ? colour : colour.opacity(o == .blackWon ? 1 : 0.18)))
                            .overlay(Capsule().strokeBorder(colour.opacity(o == .blackWon ? 0 : 0.6), lineWidth: 1))
                        Text(outcomeLabel(o)).font(.system(size: 10.5, weight: .semibold)).foregroundStyle(o == .won || o == .lost ? colour : theme.muted)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            actions(game)
        }
        .padding(.vertical, 14)
        .padding(.leading, 12)
        .padding(.trailing, 14)
        .glass(theme, radius: 22)
    }

    /// Date, time control, length and how it ended: one line where there's room, two on the outer display.
    private func details(_ game: GameRecord) -> some View {
        let date = game.date.formatted(date: .abbreviated, time: game.imported == true ? .omitted : .shortened)
        let rest = (["\(game.setup.time.label)", "\((game.sans.count + 1) / 2) moves"] + [game.termination].compactMap { $0 }).joined(separator: "  ·  ")
        return ViewThatFits(in: .horizontal) {
            Text("\(date)  ·  \(rest)").lineLimit(1).fixedSize()
            VStack(alignment: .leading, spacing: 2) {
                Text(date).lineLimit(1)
                Text(rest).lineLimit(1)
            }
        }
        .font(.system(size: 11.5)).foregroundStyle(theme.muted)
    }
}

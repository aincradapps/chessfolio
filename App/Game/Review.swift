import Charts
import SwiftUI

/// Game review: Stockfish looks at every position of a finished game, rates each move from best to
/// blunder, and works out each side's accuracy, the same way Lichess does.
@MainActor
@Observable
final class ReviewModel {
    enum Grade: Int, CaseIterable, Codable {
        case book, best, excellent, good, inaccuracy, mistake, blunder

        var label: String {
            switch self {
            case .book: "Book"
            case .best: "Best"
            case .excellent: "Excellent"
            case .good: "Good"
            case .inaccuracy: "Inaccuracy"
            case .mistake: "Mistake"
            case .blunder: "Blunder"
            }
        }

        var mark: String {
            switch self {
            case .book: "📖"
            case .best: "★"
            case .excellent: "!"
            case .good: "✓"
            case .inaccuracy: "?!"
            case .mistake: "?"
            case .blunder: "??"
            }
        }

        var colour: Color {
            switch self {
            case .book: Color(hex: 0xA88B68)
            case .best: Color(hex: 0x6FCF97)
            case .excellent: Color(hex: 0x8FD3A8)
            case .good: Color(hex: 0x9EA3B5)
            case .inaccuracy: Color(hex: 0xE8C15A)
            case .mistake: Color(hex: 0xF0904A)
            case .blunder: Color(hex: 0xE5534B)
            }
        }

        var isError: Bool { self == .inaccuracy || self == .mistake || self == .blunder }
    }

    /// The engine's view of one position, from White's side.
    struct Eval: Codable {
        let centipawns: Int?
        let mate: Int?
        let bestUCI: String?
        let bestSAN: String?

        /// White's chance of winning, 0 to 100, from Lichess's published curve.
        var whiteWin: Double {
            if let mate { return mate > 0 ? 100 : 0 }
            let cp = Double(centipawns ?? 0)
            return 50 + 50 * (2 / (1 + exp(-0.00368208 * cp)) - 1)
        }

        var text: String {
            if let mate { return mate > 0 ? "M\(mate)" : "-M\(-mate)" }
            return String(format: "%+.1f", Double(centipawns ?? 0) / 100)
        }
    }

    let record: GameRecord
    private(set) var positions: [Position] = []
    private(set) var evals: [Eval?] = []
    private(set) var grades: [Grade?] = []
    private(set) var accuracy: [Double?] = []
    private(set) var progress = 0.0
    private(set) var done = false
    private(set) var index = 0
    private(set) var board: GameModel
    private var task: Task<Void, Never>?
    private var bookUntil = 0
    /// Coach explanations already written, by ply, kept with the saved review.
    private(set) var coachNotes: [Int: String] = [:]

    init(record: GameRecord) {
        self.record = record
        board = Self.freshBoard(record)
        guard var p = Position(fen: record.startFEN) else { return }
        positions = [p]
        for uci in record.moves {
            guard let m = p.legalMoves().first(where: { $0.uci == uci }) else { break }
            p = p.applying(m)
            positions.append(p)
        }
        evals = Array(repeating: nil, count: positions.count)
        grades = Array(repeating: nil, count: positions.count)
        accuracy = Array(repeating: nil, count: positions.count)
        // Moves count as "book" while every position so far has an opening name.
        for (i, pos) in positions.enumerated().dropFirst() {
            if Openings.opening(forKey: pos.repetitionKey) != nil { bookUntil = i } else { break }
        }
        if let saved = ReviewStore.load(record), saved.evals.count == positions.count {
            evals = saved.evals
            grades = saved.grades
            accuracy = saved.accuracy
            coachNotes = saved.coach
            progress = 1
            done = true
        }
        index = plies
        go(to: plies, animated: false)
    }

    private func persist() {
        guard done else { return }
        ReviewStore.save(.init(moves: record.moves, evals: evals, grades: grades, accuracy: accuracy, coach: coachNotes, lastOpened: Date()), for: record)
    }

    func noteCoach(_ text: String, at ply: Int) {
        coachNotes[ply] = text
        persist()
    }

    private static func freshBoard(_ record: GameRecord) -> GameModel {
        var setup = GameSetup(mode: .twoPlayers)
        setup.time = TimeControl(minutes: 0)
        let model = GameModel(setup: setup, fen: record.startFEN, persistent: false)
        model.flipped = record.setup.mode == .engine && !record.setup.humanWhite
        return model
    }

    var plies: Int { positions.count - 1 }
    var sans: [String] { Array(record.sans.prefix(plies)) }

    func start() {
        guard task == nil, !done else { return }
        task = Task { [weak self] in await self?.run() }
    }

    func stop() {
        task?.cancel()
        task = nil
        Task { await ChessEngine.shared.cancel() }
    }

    private func run() async {
        for i in 0..<positions.count {
            if Task.isCancelled { return }
            evals[i] = await evaluate(i)
            if i > 0 { grade(i) }
            progress = Double(i + 1) / Double(positions.count)
        }
        done = true
        persist()
    }

    private func evaluate(_ i: Int) async -> Eval {
        let p = positions[i]
        if p.legalMoves().isEmpty {
            // Checkmate is decided; stalemate is level.
            if p.sideInCheck { return Eval(centipawns: nil, mate: p.whiteToMove ? -1 : 1, bestUCI: nil, bestSAN: nil) }
            return Eval(centipawns: 0, mate: nil, bestUCI: nil, bestSAN: nil)
        }
        let e = await ChessEngine.shared.evaluate(startFEN: record.startFEN, moves: Array(record.moves.prefix(i)), milliseconds: 250)
        let sign = p.whiteToMove ? 1 : -1
        let san = e.best.flatMap { uci in p.legalMoves().first { $0.uci == uci } }.map { p.san($0) }
        return Eval(centipawns: e.centipawns.map { $0 * sign }, mate: e.mate.map { $0 * sign }, bestUCI: e.best, bestSAN: san)
    }

    /// Rates the move that led to position `i` by how much it lowered the mover's winning chances.
    private func grade(_ i: Int) {
        guard let before = evals[i - 1], let after = evals[i] else { return }
        let whiteMoved = positions[i - 1].whiteToMove
        let winBefore = whiteMoved ? before.whiteWin : 100 - before.whiteWin
        let winAfter = whiteMoved ? after.whiteWin : 100 - after.whiteWin
        let drop = max(0, winBefore - winAfter)
        accuracy[i] = min(100, max(0, 103.1668 * exp(-0.04354 * drop) - 3.1669))
        if i <= bookUntil { grades[i] = .book; return }
        if record.moves[i - 1] == before.bestUCI { grades[i] = .best; return }
        switch drop {
        case ..<2: grades[i] = .excellent
        case ..<5: grades[i] = .good
        case ..<10: grades[i] = .inaccuracy
        case ..<20: grades[i] = .mistake
        default: grades[i] = .blunder
        }
    }

    /// Average accuracy of one side's moves, 0 to 100.
    func accuracy(white: Bool) -> Double? {
        let mine = (1..<max(1, positions.count)).filter { positions[$0 - 1].whiteToMove == white }.compactMap { accuracy[$0] }
        return mine.isEmpty ? nil : mine.reduce(0, +) / Double(mine.count)
    }

    func count(_ grade: Grade, white: Bool) -> Int {
        (1..<max(1, positions.count)).filter { positions[$0 - 1].whiteToMove == white && grades[$0] == grade }.count
    }

    // MARK: Stepping through

    func go(to target: Int, animated: Bool = true) {
        let t = max(0, min(plies, target))
        if animated && t == index + 1 {
            if let m = positions[index].legalMoves().first(where: { $0.uci == record.moves[index] }) {
                withAnimation(.spring(response: 0.38, dampingFraction: 0.84)) { board.play(m) }
            }
        } else if animated && t == index - 1 {
            withAnimation(.spring(response: 0.38, dampingFraction: 0.84)) { board.undo() }
        } else {
            let fresh = Self.freshBoard(record)
            fresh.flipped = board.flipped
            for k in 0..<t {
                if let m = positions[k].legalMoves().first(where: { $0.uci == record.moves[k] }) { fresh.play(m) }
            }
            board = fresh
        }
        index = t
    }

    /// The engine's best move from the position on the board, for the arrow.
    var bestHere: (from: Int, to: Int)? {
        guard let uci = evals[index]?.bestUCI, uci.count >= 4 else { return nil }
        let chars = Array(uci)
        guard let f = Square.parse(Substring(String(chars[0...1]))), let t = Square.parse(Substring(String(chars[2...3]))) else { return nil }
        return (f, t)
    }
}

/// Draws an arrow from one square to another over the board, such as the engine's best move.
struct BoardArrow: View {
    let from: Int
    let to: Int
    let size: CGFloat
    let flipped: Bool
    let colour: Color

    private func centre(_ s: Int) -> CGPoint {
        let sq = size / 8
        let col = flipped ? 7 - Square.file(s) : Square.file(s)
        let row = flipped ? 7 - Square.row(s) : Square.row(s)
        return CGPoint(x: (CGFloat(col) + 0.5) * sq, y: (CGFloat(row) + 0.5) * sq)
    }

    var body: some View {
        Canvas { gc, _ in
            let a = centre(from), b = centre(to)
            let sq = size / 8
            let angle = atan2(b.y - a.y, b.x - a.x)
            let head = sq * 0.42
            let end = CGPoint(x: b.x - cos(angle) * head * 0.8, y: b.y - sin(angle) * head * 0.8)
            var shaft = Path()
            shaft.move(to: a)
            shaft.addLine(to: end)
            gc.stroke(shaft, with: .color(colour), style: StrokeStyle(lineWidth: sq * 0.17, lineCap: .round))
            var tip = Path()
            tip.move(to: b)
            tip.addLine(to: CGPoint(x: b.x - cos(angle - 0.5) * head, y: b.y - sin(angle - 0.5) * head))
            tip.addLine(to: CGPoint(x: b.x - cos(angle + 0.5) * head, y: b.y - sin(angle + 0.5) * head))
            tip.closeSubpath()
            gc.fill(tip, with: .color(colour))
        }
        .frame(width: size, height: size)
        .allowsHitTesting(false)
    }
}

/// The review screen: the board, an evaluation graph, accuracy, each move's rating and what was better.
struct ReviewView: View {
    let theme: DuoTheme
    @State private var review: ReviewModel
    @Environment(\.dismiss) private var dismiss

    @State private var coachText: String?
    @Environment(\.openPage) private var openPage
    @State private var coachTask: Task<Void, Never>?
    @State private var arrows: [BoardMark] = []
    @State private var circles: [Int] = []

    /// An arrow you draw on the board.
    struct BoardMark: Hashable { let from: Int; let to: Int }

    init(theme: DuoTheme, record: GameRecord) {
        self.theme = theme
        _review = State(initialValue: ReviewModel(record: record))
    }

    init(theme: DuoTheme, model: ReviewModel) {
        self.theme = theme
        _review = State(initialValue: model)
    }

    private static let boardBase: CGFloat = 512

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let wide = size.width > size.height
            ZStack {
                ThemeBackground(theme: theme)
                if wide {
                    HStack(alignment: .top, spacing: 20) {
                        VStack(spacing: 12) {
                            boardArea(min(size.height - 210, size.width * 0.5))
                            coach
                            Spacer(minLength: 0)
                        }
                        .frame(width: min(size.height - 210, size.width * 0.5))
                        .frame(maxHeight: .infinity)
                        panel
                    }
                    .padding(.horizontal, 22)
                    .padding(.vertical, 18)
                } else {
                    // Portrait and the outer display: one scrolling column.
                    let column = VStack(spacing: 14) {
                        header
                        boardArea(min(size.width - 40, size.height * 0.46))
                        panelBody(scrollingList: false)
                    }
                    .padding(.horizontal, 18)
                    .padding(.top, 14)
                    .padding(.bottom, 24)
                    if Snapshots.active { column } else { ScrollView(showsIndicators: false) { column } }
                }
            }
        }
        .preferredColorScheme(theme.colorScheme)
        .onAppear { review.start() }
        .onChange(of: review.index) { old, new in
            if new == old + 1, new <= review.sans.count { Sounds.shared.play(san: review.sans[new - 1]) }
        }
        .onDisappear { review.stop() }
    }

    // MARK: Board

    private func boardArea(_ side: CGFloat) -> some View {
        let s = (side / 1.11 / 8).rounded(.down) * 8
        let scale = s / Self.boardBase
        let outer = (Self.boardBase + 2 * BoardView.frameWidth(for: Self.boardBase)) * scale
        return VStack(spacing: 12) {
            ZStack {
                BoardView(model: review.board, theme: theme, size: Self.boardBase, interactive: false)
                if let best = review.bestHere, review.index < review.plies || review.done {
                    BoardArrow(from: best.from, to: best.to, size: Self.boardBase, flipped: review.board.flipped,
                               colour: Color(hex: 0x6FCF97).opacity(0.75))
                }
                markup
            }
            .scaleEffect(scale)
            .frame(width: outer, height: outer)
            navigation
        }
    }

    private var navigation: some View {
        HStack(spacing: 16) {
            navButton("backward.end.fill") { review.go(to: 0) }
            navButton("chevron.left") { review.go(to: review.index - 1) }
            Text("\(review.index) / \(review.plies)")
                .font(.system(size: 12, weight: .medium).monospacedDigit())
                .foregroundStyle(theme.muted)
                .frame(width: 64)
            navButton("chevron.right") { review.go(to: review.index + 1) }
            navButton("forward.end.fill") { review.go(to: review.plies) }
        }
    }

    private func navButton(_ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(theme.text)
                .frame(width: 42, height: 42)
                .glass(theme, radius: 21)
        }
        .buttonStyle(.plain)
    }

    // MARK: Panel

    private var panel: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            panelBody(scrollingList: true, withCoach: false)
        }
    }

    private var header: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 3) {
                Text("REVIEW").font(DuoFont.label()).tracking(2.4).foregroundStyle(theme.muted)
                Text("\(review.record.whiteName)  v  \(review.record.blackName)")
                    .font(DuoFont.serif(24)).foregroundStyle(theme.text).lineLimit(1).minimumScaleFactor(0.7)
                Text([review.record.result, review.record.opening ?? Openings.opening(startFEN: review.record.startFEN, moves: review.record.moves)?.name]
                        .compactMap { $0 }.joined(separator: " · "))
                    .font(DuoFont.serif(14, italic: true)).foregroundStyle(theme.metal).lineLimit(1)
            }
            Spacer()
            if RecordingStore.has(review.record.id) {
                Button { openPage(.matchVideo(review.record, ply: review.index)) } label: {
                    Image(systemName: "video")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(theme.metal)
                        .frame(width: 36, height: 36)
                        .glass(theme, radius: 18)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Match video")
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
    }

    private func panelBody(scrollingList: Bool, withCoach: Bool = true) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            graph
            if review.done { accuracyRow } else { progressRow }
            currentMove
            if withCoach { coach }
            if scrollingList { moveList } else { rows }
        }
    }

    private var progressRow: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Stockfish is reviewing every move…").font(DuoFont.serif(15, italic: true)).foregroundStyle(theme.muted)
            GeometryReader { p in
                ZStack(alignment: .leading) {
                    Capsule().fill(theme.panel)
                    Capsule().fill(theme.metalGradient).frame(width: p.size.width * review.progress)
                }
            }
            .frame(height: 5)
        }
    }

    /// White's winning chances over the game; tap or drag to jump to a move.
    private var graph: some View {
        Chart {
            ForEach(Array(review.evals.enumerated()), id: \.offset) { i, eval in
                if let eval {
                    AreaMark(x: .value("Move", i), yStart: .value("Base", 0), yEnd: .value("White", eval.whiteWin))
                        .foregroundStyle(LinearGradient(colors: [Color(hex: 0xF6EEDD).opacity(0.85), Color(hex: 0xE2D6C0).opacity(0.6)], startPoint: .top, endPoint: .bottom))
                        .interpolationMethod(.monotone)
                }
            }
            RuleMark(y: .value("Level", 50)).foregroundStyle(theme.metal.opacity(0.35)).lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
            RuleMark(x: .value("Here", review.index)).foregroundStyle(theme.metal).lineStyle(StrokeStyle(lineWidth: 1.5))
            ForEach(1..<max(1, review.grades.count), id: \.self) { i in
                if let g = review.grades[i], g == .mistake || g == .blunder, let e = review.evals[i] {
                    PointMark(x: .value("Move", i), y: .value("White", e.whiteWin)).foregroundStyle(g.colour).symbolSize(28)
                }
            }
        }
        .chartXScale(domain: 0...max(1, review.plies))
        .chartYScale(domain: 0...100)
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
        .chartOverlay { chart in
            GeometryReader { geo in
                Rectangle().fill(.clear).contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 0).onChanged { value in
                        if let x: Double = chart.value(atX: value.location.x - geo[chart.plotFrame!].origin.x) {
                            review.go(to: Int(x.rounded()), animated: false)
                        }
                    })
            }
        }
        .frame(height: 70)
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 16).fill(Color(hex: 0x1A1B22)))
    }

    private var accuracyRow: some View {
        HStack(spacing: 10) {
            ForEach([true, false], id: \.self) { white in
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        PieceIcon(theme: theme, piece: Piece(kind: .king, white: white), height: 20)
                        Text(white ? review.record.whiteName : review.record.blackName)
                            .font(DuoFont.serif(16)).foregroundStyle(theme.text).lineLimit(1)
                    }
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text(verbatim: review.accuracy(white: white).map { String(format: "%.0f", $0) } ?? "—")
                            .font(DuoFont.clock(26, weight: .light))
                            .foregroundStyle(theme.text)
                        Text("accuracy").font(.system(size: 10.5)).foregroundStyle(theme.muted)
                    }
                    HStack(spacing: 8) {
                        ForEach([ReviewModel.Grade.inaccuracy, .mistake, .blunder], id: \.self) { g in
                            HStack(spacing: 3) {
                                Circle().fill(g.colour).frame(width: 6, height: 6)
                                Text("\(review.count(g, white: white))").font(.system(size: 11, weight: .semibold).monospacedDigit()).foregroundStyle(theme.text)
                            }
                        }
                    }
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .glass(theme, radius: 18)
            }
        }
    }

    /// The move on the board: its rating, and what the engine preferred.
    // MARK: Markup

    /// Draw on the board with a finger or Apple Pencil: drag between squares for an arrow,
    /// tap a square for a circle. Marks clear when you move to another position.
    private var markup: some View {
        let size = Self.boardBase, sq = size / 8
        let flipped = review.board.flipped
        func square(_ p: CGPoint) -> Int? {
            let col = Int(floor(p.x / sq)), row = Int(floor(p.y / sq))
            guard (0..<8).contains(col), (0..<8).contains(row) else { return nil }
            return flipped ? (7 - row) * 8 + (7 - col) : row * 8 + col
        }
        func centre(_ s: Int) -> CGPoint {
            let col = flipped ? 7 - Square.file(s) : Square.file(s)
            let row = flipped ? 7 - Square.row(s) : Square.row(s)
            return CGPoint(x: (CGFloat(col) + 0.5) * sq, y: (CGFloat(row) + 0.5) * sq)
        }
        return ZStack {
            ForEach(arrows, id: \.self) { a in
                BoardArrow(from: a.from, to: a.to, size: size, flipped: flipped, colour: theme.metal.opacity(0.85))
            }
            ForEach(circles, id: \.self) { c in
                Circle()
                    .strokeBorder(theme.metal.opacity(0.9), lineWidth: sq * 0.07)
                    .frame(width: sq * 0.9, height: sq * 0.9)
                    .position(centre(c))
            }
            Color.clear
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0).onEnded { v in
                    guard let a = square(v.startLocation), let b = square(v.location) else { return }
                    withAnimation(.smooth(duration: 0.2)) {
                        if a == b {
                            if let i = circles.firstIndex(of: a) { circles.remove(at: i) } else { circles.append(a) }
                        } else {
                            let mark = BoardMark(from: a, to: b)
                            if let i = arrows.firstIndex(of: mark) { arrows.remove(at: i) } else { arrows.append(mark) }
                        }
                    }
                })
        }
        .frame(width: size, height: size)
        .onChange(of: review.index) { _, _ in arrows = []; circles = [] }
    }

    // MARK: Coach

    /// Plain-English words on the move shown: Apple's on-device model when available,
    /// otherwise a sentence built from the same engine facts.
    @ViewBuilder private var coach: some View {
        if let facts = coachFacts {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "sparkles")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(theme.metal)
                    .padding(.top, 2)
                VStack(alignment: .leading, spacing: 4) {
                    Text(coachText ?? facts.plain)
                        .font(DuoFont.serif(16))
                        .foregroundStyle(theme.text)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(coachText != nil ? "Coach · Apple Intelligence, on device, from Stockfish's findings" : "From Stockfish's findings")
                        .font(.system(size: 10)).foregroundStyle(theme.faint)
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glass(theme, radius: 14)
            .onAppear { askCoach(facts) }
            .onChange(of: facts.key) { _, _ in askCoach(facts) }
        }
    }

    private var coachFacts: Coach.Facts? {
        let i = review.index
        guard i > 0, let grade = review.grades[i], let before = review.evals[i - 1], let after = review.evals[i] else { return nil }
        let white = review.positions[i - 1].whiteToMove
        let wb = white ? before.whiteWin : 100 - before.whiteWin
        let wa = white ? after.whiteWin : 100 - after.whiteWin
        let played = review.sans[i - 1]
        return Coach.Facts(mover: white ? "White" : "Black", move: played, grade: grade.label,
                           winBefore: Int(wb.rounded()), winAfter: Int(wa.rounded()),
                           best: before.bestSAN == played ? nil : before.bestSAN,
                           evalAfter: after.text, fen: review.positions[i].fen)
    }

    private func askCoach(_ facts: Coach.Facts) {
        coachTask?.cancel()
        let ply = review.index
        coachText = review.coachNotes[ply]
        guard coachText == nil, Coach.shared.modelAvailable else { return }
        coachTask = Task {
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            let text = await Coach.shared.explain(facts)
            guard !Task.isCancelled else { return }
            withAnimation(.smooth(duration: 0.3)) { coachText = text }
            if let text { review.noteCoach(text, at: ply) }
        }
    }

    @ViewBuilder private var currentMove: some View {
        if review.index > 0 {
            let i = review.index
            let san = review.sans[i - 1]
            let white = review.positions[i - 1].whiteToMove
            let grade = review.grades[i]
            let better = review.evals[i - 1]
            HStack(spacing: 10) {
                Text(verbatim: "\(review.positions[i - 1].fullmove)\(white ? "." : "…")")
                    .font(DuoFont.serif(15, italic: true)).foregroundStyle(theme.faint)
                MoveCell(theme: theme, san: san, white: white, size: 15)
                if let grade {
                    Text(grade.label)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(grade.colour)
                }
                Spacer()
                if let grade, grade.isError, let bestSAN = better?.bestSAN {
                    HStack(spacing: 4) {
                        Text("Best was").font(.system(size: 11.5)).foregroundStyle(theme.muted)
                        MoveCell(theme: theme, san: bestSAN, white: white, size: 13)
                    }
                } else if let e = review.evals[i] {
                    Text(e.text).font(.system(size: 12, weight: .semibold).monospacedDigit()).foregroundStyle(theme.muted)
                }
            }
            .padding(.horizontal, 12)
            .frame(height: 44)
            .glass(theme, radius: 14)
        } else {
            Text("Starting position").font(DuoFont.serif(15, italic: true)).foregroundStyle(theme.muted)
                .padding(.horizontal, 12).frame(height: 44, alignment: .leading).frame(maxWidth: .infinity, alignment: .leading)
                .glass(theme, radius: 14)
        }
    }

    @ViewBuilder private var moveList: some View {
        if Snapshots.active { rows } else {
        ScrollViewReader { reader in
            ScrollView(showsIndicators: false) {
                LazyVStack(spacing: 2) {
                    ForEach(0..<((review.plies + 1) / 2), id: \.self) { row in
                        HStack(spacing: 2) {
                            Text("\(row + 1)").font(DuoFont.serif(14, italic: true)).foregroundStyle(theme.faint).frame(width: 22, alignment: .leading)
                            cell(2 * row + 1).frame(maxWidth: .infinity, alignment: .leading)
                            cell(2 * row + 2).frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .padding(.horizontal, 4)
                        .padding(.vertical, 3)
                        .background(RoundedRectangle(cornerRadius: 8).fill(row % 2 == 0 ? theme.panel : .clear))
                        .id(row)
                    }
                }
            }
            .onChange(of: review.index) { _, i in withAnimation { reader.scrollTo(max(0, (i - 1) / 2), anchor: .center) } }
        }
        }
    }

    private var rows: some View {
        VStack(spacing: 2) {
            ForEach(0..<((review.plies + 1) / 2), id: \.self) { row in
                HStack(spacing: 2) {
                    Text("\(row + 1)").font(DuoFont.serif(14, italic: true)).foregroundStyle(theme.faint).frame(width: 22, alignment: .leading)
                    cell(2 * row + 1).frame(maxWidth: .infinity, alignment: .leading)
                    cell(2 * row + 2).frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.horizontal, 4)
                .padding(.vertical, 3)
                .background(RoundedRectangle(cornerRadius: 8).fill(row % 2 == 0 ? theme.panel : .clear))
            }
        }
    }

    /// One move in the list: tap to jump there. A coloured mark shows its rating.
    @ViewBuilder private func cell(_ ply: Int) -> some View {
        if ply <= review.plies {
            Button { review.go(to: ply, animated: abs(ply - review.index) == 1) } label: {
                HStack(spacing: 3) {
                    MoveCell(theme: theme, san: review.sans[ply - 1], white: review.positions[ply - 1].whiteToMove, current: ply == review.index, size: 13)
                    if let g = review.grades[ply], g != .good, g != .excellent {
                        Text(g.mark).font(.system(size: 10, weight: .bold)).foregroundStyle(g.colour)
                    }
                }
            }
            .buttonStyle(.plain)
        } else {
            Color.clear.frame(height: 20)
        }
    }
}

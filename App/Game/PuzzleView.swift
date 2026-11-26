import Charts
import SwiftUI

/// Puzzles: find the best move. Your puzzle rating rises and falls with each one, as on Lichess.
struct PuzzleView: View {
    let theme: DuoTheme
    @State private var session: PuzzleSession
    @Environment(\.dismiss) private var dismiss

    init(theme: DuoTheme, daily: Bool = false) {
        self.theme = theme
        _session = State(initialValue: daily ? PuzzleSession(puzzle: PuzzleBank.daily(), daily: true) : PuzzleSession())
    }

    private static let boardBase: CGFloat = 512

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let wide = size.width > size.height
            ZStack {
                ThemeBackground(theme: theme)
                if wide {
                    HStack(alignment: .center, spacing: 24) {
                        board(min(size.height - 40, size.width * 0.52))
                        panel.frame(maxHeight: .infinity, alignment: .top)
                    }
                    .padding(.horizontal, 22)
                    .padding(.vertical, 18)
                } else {
                    let column = VStack(spacing: 16) {
                        header
                        board(min(size.width - 36, size.height * 0.5))
                        status
                        actions
                        stats
                    }
                    .padding(.horizontal, 18)
                    .padding(.top, 12)
                    .padding(.bottom, 24)
                    if Snapshots.active { column } else { ScrollView(showsIndicators: false) { column } }
                }
            }
        }
        .preferredColorScheme(theme.colorScheme)
        .onChange(of: session.board.uciMoves) { _, _ in session.check() }
        .sensoryFeedback(trigger: session.state) { _, s in
            guard Sounds.hapticsEnabled else { return nil }
            return s == .solved ? .success : s == .wrong ? .error : nil
        }
        .onChange(of: session.state) { _, s in
            if s == .solved { Sounds.shared.play(.correct) } else if s == .wrong { Sounds.shared.play(.wrong) }
        }
        .onChange(of: session.board.moveCount) { old, new in
            if new > old, let san = session.board.sans.last, session.state != .solved { Sounds.shared.play(san: san) }
        }
    }

    // MARK: Board

    private func board(_ side: CGFloat) -> some View {
        let s = (side / 1.11 / 8).rounded(.down) * 8
        let scale = s / Self.boardBase
        let outer = (Self.boardBase + 2 * BoardView.frameWidth(for: Self.boardBase)) * scale
        return BoardView(model: session.board, theme: theme, size: Self.boardBase, interactive: session.acceptsMoves)
            .scaleEffect(scale)
            .frame(width: outer, height: outer)
            .overlay {
                if session.state == .solved {
                    Image(systemName: session.solvedClean ? "checkmark.seal.fill" : "checkmark.circle")
                        .font(.system(size: 64, weight: .semibold))
                        .foregroundStyle(session.solvedClean ? AnyShapeStyle(theme.metalGradient) : AnyShapeStyle(theme.muted))
                        .shadow(color: .black.opacity(0.4), radius: 12)
                        .transition(.scale.combined(with: .opacity))
                }
            }
            .animation(.spring(response: 0.45, dampingFraction: 0.7), value: session.state)
    }

    // MARK: Panel

    private var panel: some View {
        VStack(alignment: .leading, spacing: 16) {
            header
            status
            actions
            stats
            Spacer(minLength: 0)
        }
    }

    private var header: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 3) {
                Text(session.daily ? "DAILY PUZZLE" : "PUZZLES").font(DuoFont.label()).tracking(2.4).foregroundStyle(theme.muted)
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(verbatim: "\(Int(session.progress.rating.rounded()))")
                        .font(DuoFont.clock(38, weight: .light))
                        .foregroundStyle(theme.text)
                    if let change = session.ratingChange, change != 0 {
                        Text(verbatim: change > 0 ? "+\(change)" : "\(change)")
                            .font(.system(size: 14, weight: .semibold).monospacedDigit())
                            .foregroundStyle(change > 0 ? Color(hex: 0x6FCF97) : Color(hex: 0xE57373))
                            .transition(.opacity)
                    }
                }
                Text("Your puzzle rating").font(.system(size: 11)).foregroundStyle(theme.muted)
            }
            Spacer()
            if !session.daily {
                Menu {
                    ForEach(PuzzleBank.practiceThemes, id: \.name) { item in
                        Button {
                            session.themeTag = item.tag
                            session.nextPuzzle()
                        } label: {
                            if session.themeTag == item.tag { Label(item.name, systemImage: "checkmark") } else { Text(item.name) }
                        }
                    }
                } label: {
                    Label(PuzzleBank.practiceThemes.first { $0.tag == session.themeTag }?.name ?? "Any", systemImage: "line.3.horizontal.decrease")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(theme.metal)
                        .padding(.horizontal, 12)
                        .frame(height: 34)
                        .glass(theme, radius: 17)
                }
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

    /// What to do now, and how it went.
    private var status: some View {
        let white = session.youPlayWhite
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                PieceIcon(theme: theme, piece: Piece(kind: .king, white: white), height: 30)
                VStack(alignment: .leading, spacing: 2) {
                    Text(headline).font(DuoFont.serif(24)).foregroundStyle(headlineColour)
                    Text(subline).font(.system(size: 12.5)).foregroundStyle(theme.muted)
                }
            }
            HStack(spacing: 6) {
                Text(verbatim: "Rated \(session.puzzle.rating)")
                    .font(.system(size: 11, weight: .semibold).monospacedDigit())
                    .foregroundStyle(theme.metal)
                    .padding(.horizontal, 10).frame(height: 24)
                    .background(Capsule().strokeBorder(theme.metal.opacity(0.5)))
                if session.state == .solved || session.state == .revealed {
                    ForEach(session.themes.prefix(3), id: \.self) { t in
                        Text(t).font(.system(size: 11, weight: .medium)).foregroundStyle(theme.text)
                            .padding(.horizontal, 10).frame(height: 24).glass(theme, radius: 12)
                    }
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glass(theme, radius: 22, active: session.state == .solved && session.solvedClean)
        .animation(.smooth(duration: 0.25), value: session.state)
    }

    private var headline: String {
        switch session.state {
        case .loading: return "Watch the move"
        case .yourMove: return "Find the best move"
        case .correct: return "Good. Keep going"
        case .wrong: return "Not that one"
        case .solved: return session.solvedClean ? "Solved" : "Solved, with help"
        case .failed, .revealed: return "Here's the solution"
        }
    }

    private var subline: String {
        let side = session.youPlayWhite ? "White" : "Black"
        switch session.state {
        case .loading: return "Your opponent moves first"
        case .yourMove, .correct: return "You play \(side)"
        case .wrong: return "Try again. The board resets"
        case .solved: return session.solvedClean ? "First try, no hints" : "Hints and retries don't raise your rating"
        case .failed, .revealed: return "Watch it play out, then try the next one"
        }
    }

    private var headlineColour: Color {
        switch session.state {
        case .wrong: return Color(hex: 0xE57373)
        case .solved: return session.solvedClean ? theme.metal : theme.text
        default: return theme.text
        }
    }

    private var actions: some View {
        HStack(spacing: 10) {
            if session.state == .solved || session.state == .revealed {
                if !session.daily {
                    actionButton("Next puzzle", symbol: "arrow.right", primary: true) { session.nextPuzzle() }
                } else {
                    actionButton("Done", symbol: "checkmark", primary: true) { dismiss() }
                }
            } else {
                actionButton("Hint", symbol: "lightbulb", primary: false) { session.hint() }
                    .disabled(!session.acceptsMoves)
                actionButton("Show solution", symbol: "eye", primary: false) { session.reveal() }
                    .disabled(session.state == .loading)
            }
        }
    }

    private func actionButton(_ title: String, symbol: String, primary: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(primary ? theme.onMetal : theme.text)
                .frame(maxWidth: .infinity)
                .frame(height: 46)
                .background {
                    if primary { Capsule().fill(theme.metalGradient) } else { Capsule().fill(theme.panel).overlay(Capsule().strokeBorder(theme.panelStroke)) }
                }
        }
        .buttonStyle(.plain)
    }

    private var stats: some View {
        HStack(spacing: 10) {
            stat("\(session.progress.solved)", "Solved")
            stat("\(session.progress.streak)", "Streak")
            stat("\(session.progress.bestStreak)", "Best")
            if session.progress.history.count > 1 {
                Chart {
                    ForEach(Array(session.progress.history.suffix(40).enumerated()), id: \.offset) { i, r in
                        LineMark(x: .value("Puzzle", i), y: .value("Rating", r))
                            .interpolationMethod(.catmullRom)
                            .foregroundStyle(theme.metal)
                    }
                }
                .chartXAxis(.hidden).chartYAxis(.hidden)
                .chartYScale(domain: .automatic(includesZero: false))
                .frame(width: 90, height: 40)
                .padding(10)
                .glass(theme, radius: 16)
            }
        }
    }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: value).font(DuoFont.clock(20)).foregroundStyle(theme.text)
            Text(label).font(.system(size: 10.5)).foregroundStyle(theme.muted)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glass(theme, radius: 16)
    }
}

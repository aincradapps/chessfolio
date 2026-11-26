import Observation
import SwiftUI

/// Live engine analysis of the game's current position, for the study page in book pose.
@MainActor
@Observable
final class AnalysisModel {
    struct Line: Identifiable {
        let id: Int
        /// From White's side: positive is good for White.
        let score: Double
        let mate: Int?
        let text: String
        let depth: Int
        /// The line's moves, for previewing on the board.
        let uci: [String]
        /// The line as the move list shows it: a move number where one belongs, then the move.
        let steps: [Step]

        struct Step: Hashable {
            let number: String?
            let san: String
            let white: Bool
        }

        var scoreText: String {
            if let mate { return mate > 0 ? "M\(mate)" : "-M\(-mate)" }
            return String(format: "%+.1f", score / 100)
        }
    }

    private(set) var lines: [Line] = []
    private(set) var running = false
    private var key = ""
    private var task: Task<Void, Never>?

    /// The best line's verdict in plain words, such as "White is slightly better".
    var verdict: String? {
        guard let best = lines.first else { return nil }
        if let mate = best.mate {
            return mate > 0 ? "White can force mate in \(mate)" : "Black can force mate in \(-mate)"
        }
        let e = best.score / 100
        let side = e > 0 ? "White" : "Black"
        switch abs(e) {
        case ..<0.35: return "The position is level"
        case ..<1.0: return "\(side) is slightly better"
        case ..<2.0: return "\(side) is better"
        case ..<4.0: return "\(side) is clearly better"
        default: return "\(side) is winning"
        }
    }

    /// Evaluation of the best line from White's side, in pawns, capped for the bar.
    var evaluation: Double {
        guard let best = lines.first else { return 0 }
        if let mate = best.mate { return mate > 0 ? 10 : -10 }
        return max(-10, min(10, best.score / 100))
    }

    func analyze(startFEN: String, moves: [String]) {
        let newKey = startFEN + moves.joined(separator: " ")
        guard newKey != key || !running else { return }
        key = newKey
        lines = []
        running = true
        guard let start = Position(fen: startFEN) else { return }
        var position = start
        for uci in moves {
            guard let m = position.legalMoves().first(where: { $0.uci == uci }) else { break }
            position = position.applying(m)
        }
        let base = position
        task?.cancel()
        task = Task { [weak self] in
            await ChessEngine.shared.analyze(startFEN: startFEN, moves: moves) { raw in
                self?.receive(raw, base: base)
            }
            if self?.key == newKey { self?.running = false }
        }
    }

    /// Lets go of the analysis without stopping the engine, because a game move is about to use it.
    func detach() {
        running = false
        key = ""
        task?.cancel()
    }

    func stop() {
        guard running else { return }
        running = false
        key = ""
        Task { await ChessEngine.shared.cancel() }
    }

    private func receive(_ raw: ChessEngine.AnalysisLine, base: Position) {
        guard running else { return }
        let sign: Double = base.whiteToMove ? 1 : -1
        let score = Double(raw.centipawns ?? 0) * sign
        let mate = raw.mate.map { base.whiteToMove ? $0 : -$0 }
        // Turn the first moves of the line into notation, starting with the move number.
        var p = base
        var parts: [String] = []
        var steps: [Line.Step] = []
        for (i, uci) in raw.moves.prefix(8).enumerated() {
            guard let m = p.legalMoves().first(where: { $0.uci == uci }) else { break }
            // Move numbers are set in italics with extra space before them, so "O-O" and "14." never run together.
            let gap = i == 0 ? "" : "\u{2002}"
            if p.whiteToMove { parts.append("\(gap)*\(p.fullmove).*") } else if i == 0 { parts.append("*\(p.fullmove)…*") }
            let number: String? = p.whiteToMove ? "\(p.fullmove)." : (i == 0 ? "\(p.fullmove)…" : nil)
            steps.append(Line.Step(number: number, san: p.san(m), white: p.whiteToMove))
            parts.append(p.san(m).replacingOccurrences(of: "x", with: "×"))
            p = p.applying(m)
        }
        let line = Line(id: raw.rank, score: score, mate: mate, text: parts.joined(separator: " "), depth: raw.depth,
                        uci: Array(raw.moves.prefix(8)), steps: steps)
        var updated = lines.filter { $0.id != raw.rank }
        updated.append(line)
        updated.sort { $0.id < $1.id }
        lines = updated
    }
}

/// The study page: who is better, and the engine's best moves from here. Tap a line to watch it on the board.
struct AnalysisPanel: View {
    let theme: DuoTheme
    let analysis: AnalysisModel
    /// Why the lines are hidden, if they are.
    let hiddenReason: String?
    /// Shown instead of lines when the game has ended with no moves left.
    var finalNote: String? = nil
    var previewing: Int? = nil
    var onPreview: (AnalysisModel.Line) -> Void = { _ in }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .firstTextBaseline) {
                Text("ENGINE").font(DuoFont.label()).tracking(2.2).foregroundStyle(theme.muted)
                Text("· best moves from here").font(.system(size: 10.5)).foregroundStyle(theme.faint)
                Spacer()
                if hiddenReason == nil, finalNote == nil, let depth = analysis.lines.first?.depth {
                    Text("\(depth) moves deep").font(.system(size: 10.5).monospacedDigit()).foregroundStyle(theme.faint)
                }
            }
            if let hiddenReason {
                note(hiddenReason)
            } else if let finalNote {
                note(finalNote)
            } else {
                Text(analysis.verdict ?? "Thinking…")
                    .font(DuoFont.serif(18))
                    .foregroundStyle(analysis.verdict == nil ? theme.faint : theme.text)
                evalBar
                ForEach(analysis.lines) { line in
                    Button { onPreview(line) } label: { row(line) }
                        .buttonStyle(.plain)
                }
                if !analysis.lines.isEmpty {
                    Text(previewing == nil ? "Tap a line to watch it on the board" : "Playing it out · tap again to return")
                        .font(.system(size: 10.5)).foregroundStyle(theme.faint)
                }
            }
        }
        .padding(14)
        .glass(theme, radius: 20)
        .animation(.smooth(duration: 0.25), value: analysis.lines.map(\.text))
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(DuoFont.serif(16, italic: true))
            .foregroundStyle(theme.muted)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func row(_ line: AnalysisModel.Line) -> some View {
        let active = previewing == line.id
        return HStack(spacing: 10) {
            Text(line.scoreText)
                .font(.system(size: 12, weight: .semibold).monospacedDigit())
                .foregroundStyle(line.id == 1 ? theme.onMetal : theme.text)
                .frame(width: 50, height: 22)
                .background {
                    if line.id == 1 { Capsule().fill(theme.metalGradient) } else { Capsule().fill(theme.panel).overlay(Capsule().strokeBorder(theme.panelStroke)) }
                }
            // The same figurines, serif and italic move numbers as the move list; the line fades out
            // at the edge rather than wrapping.
            HStack(spacing: 2) {
                ForEach(Array(line.steps.enumerated()), id: \.offset) { i, step in
                    if let number = step.number {
                        Text(number)
                            .font(DuoFont.serif(14, italic: true))
                            .foregroundStyle(theme.faint)
                            .padding(.leading, i == 0 ? 0 : 6)
                            .fixedSize()
                    }
                    MoveCell(theme: theme, san: step.san, white: step.white, size: 13)
                        .fixedSize()
                }
            }
            .fixedSize(horizontal: true, vertical: false)
            .opacity(line.id == 1 || active ? 1 : 0.8)
            .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
            .clipped()
            .mask(LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: 0.86), .init(color: .clear, location: 1)],
                                 startPoint: .leading, endPoint: .trailing))
            Image(systemName: active ? "stop.fill" : "play.fill")
                .font(.system(size: 9))
                .foregroundStyle(theme.metal.opacity(active ? 1 : 0.6))
        }
        .padding(.vertical, 3)
        .padding(.horizontal, 4)
        .background {
            if active { RoundedRectangle(cornerRadius: 8).fill(theme.metal.opacity(0.12)) }
        }
        .contentShape(Rectangle())
    }

    /// White's share grows from the left; the gold tick marks an even position.
    private var evalBar: some View {
        VStack(spacing: 3) {
            GeometryReader { proxy in
                let share = 0.5 + analysis.evaluation / 20
                ZStack(alignment: .leading) {
                    Capsule().fill(Color(hex: 0x1A1B22))
                    Capsule()
                        .fill(LinearGradient(colors: [Color(hex: 0xFBF6EC), Color(hex: 0xE2D6C0)], startPoint: .top, endPoint: .bottom))
                        .frame(width: max(6, proxy.size.width * share))
                    Rectangle().fill(theme.metal).frame(width: 1.5).offset(x: proxy.size.width / 2)
                }
            }
            .frame(height: 8)
            .overlay(Capsule().strokeBorder(theme.panelStroke, lineWidth: 1))
            HStack {
                Text("White").font(.system(size: 9.5, weight: .medium)).foregroundStyle(theme.faint)
                Spacer()
                Text("Black").font(.system(size: 9.5, weight: .medium)).foregroundStyle(theme.faint)
            }
        }
        .animation(.spring(response: 0.5, dampingFraction: 0.85), value: analysis.evaluation)
    }
}

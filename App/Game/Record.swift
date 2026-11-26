import Charts
import SwiftUI

/// Results and ratings worked out from the game library.
/// Rated games are engine games without takebacks; every finished engine game counts in the record.
struct RecordStats {
    enum Speed: String, CaseIterable, Identifiable {
        case blitz = "Blitz", rapid = "Rapid", classical = "Classical"
        var id: String { rawValue }

        /// Bullet games count as blitz, and untimed games as classical.
        init(_ time: TimeControl) {
            switch time.category {
            case "Bullet", "Blitz": self = .blitz
            case "Rapid": self = .rapid
            default: self = .classical
            }
        }
    }

    struct Rating {
        var value: Double = 1500
        var games = 0
        var history: [(date: Date, value: Double)] = []
        var lastChange: Double = 0
        /// Fewer than ten rated games: the number is still settling.
        var provisional: Bool { games < 10 }
    }

    struct Tally {
        var wins = 0, draws = 0, losses = 0
        var games: Int { wins + draws + losses }
        var points: Double { Double(wins) + Double(draws) / 2 }
        var percent: Int { games == 0 ? 0 : Int((points / Double(games) * 100).rounded()) }
        mutating func add(_ score: Double) {
            if score == 1 { wins += 1 } else if score == 0 { losses += 1 } else { draws += 1 }
        }
    }

    /// Full strength is treated as about 3200 Elo when working out ratings.
    static let fullStrengthElo = 3200.0

    var ratings: [Speed: Rating] = [:]
    var overall = Tally()
    var byOpponent: [Int: Tally] = [:]
    var streak = 0                 // positive: wins in a row; negative: losses in a row
    var bestWin: Opponent?
    var headToHead: [(names: String, tally: Tally)] = []

    init(games: [GameRecord]) {
        let finished = games.filter { $0.result != nil && $0.imported != true }.sorted { $0.date < $1.date }
        var pairs: [String: Tally] = [:]
        for game in finished {
            guard let result = game.result else { continue }
            let whiteScore = result == "1-0" ? 1.0 : result == "0-1" ? 0.0 : 0.5
            if let opponent = game.setup.opponent {
                let mine = game.setup.humanWhite ? whiteScore : 1 - whiteScore
                overall.add(mine)
                byOpponent[opponent.id, default: Tally()].add(mine)
                if mine == 1 {
                    streak = max(1, streak + 1)
                    if (opponent.elo ?? 9999) > (bestWin?.elo ?? 0) { bestWin = opponent }
                } else if mine == 0 {
                    streak = min(-1, streak - 1)
                } else {
                    streak = 0
                }
                // Only rated games move the rating: no takebacks allowed.
                if !game.setup.casual {
                    let speed = Speed(game.setup.time)
                    var r = ratings[speed] ?? Rating()
                    let opp = Double(opponent.elo ?? Int(Self.fullStrengthElo))
                    let expected = 1 / (1 + pow(10, (opp - r.value) / 400))
                    let k: Double = r.games < 10 ? 40 : 20
                    let change = k * (mine - expected)
                    r.value = max(100, r.value + change)
                    r.lastChange = change
                    r.games += 1
                    r.history.append((game.date, r.value))
                    ratings[speed] = r
                }
            } else if game.setup.mode == .twoPlayers {
                let white = game.setup.name(white: true), black = game.setup.name(white: false)
                guard white != "White" || black != "Black" else { continue }
                // Keep each pairing in one order, so A v B and B v A share a record.
                let (first, second, firstScore) = white < black ? (white, black, whiteScore) : (black, white, 1 - whiteScore)
                pairs["\(first)  v  \(second)", default: Tally()].add(firstScore)
            }
        }
        headToHead = pairs.map { ($0.key, $0.value) }.sorted { $0.tally.games > $1.tally.games }
    }
}

/// The Record page: a rating for each speed, the overall record, and the record against each opponent.
struct RecordView: View {
    let theme: DuoTheme
    private let stats: RecordStats
    @Environment(\.dismiss) private var dismiss

    init(theme: DuoTheme, games: [GameRecord]? = nil) {
        self.theme = theme
        stats = RecordStats(games: games ?? GameStore.all())
    }

    var body: some View {
        ZStack {
            ThemeBackground(theme: theme)
            if Snapshots.active { page } else { ScrollView { page } }
        }
        .preferredColorScheme(theme.colorScheme)
    }

    private var page: some View {
        VStack(alignment: .leading, spacing: 26) {
            header
            section("Rating") { ratings }
            section("Against the engine") { summary }
            section("Opponents") { opponents }
            if !stats.headToHead.isEmpty { section("Head to head") { headToHead } }
            Text("Your rating moves only in rated games: games against the engine with takebacks turned off. Casual games still count in your record.")
                .font(.system(size: 11.5))
                .foregroundStyle(theme.faint)
        }
        .padding(24)
        .frame(maxWidth: 760)
        .frame(maxWidth: .infinity)
    }

    private var header: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 2) {
                Text("RECORD").font(DuoFont.label()).tracking(2.4).foregroundStyle(theme.muted)
                Text("Your chess").font(DuoFont.serif(34)).foregroundStyle(theme.text)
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

    // MARK: Ratings

    private var ratings: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 190), spacing: 12)], spacing: 12) {
            ForEach(RecordStats.Speed.allCases) { speed in
                ratingCard(speed, stats.ratings[speed])
            }
        }
    }

    private func ratingCard(_ speed: RecordStats.Speed, _ rating: RecordStats.Rating?) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(speed.rawValue.uppercased()).font(DuoFont.label(10)).tracking(1.8).foregroundStyle(theme.metal)
            if let rating {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(verbatim: "\(Int(rating.value.rounded()))\(rating.provisional ? "?" : "")")
                        .font(DuoFont.clock(36, weight: .light))
                        .tracking(-1)
                        .foregroundStyle(theme.text)
                    let change = Int(rating.lastChange.rounded())
                    if change != 0 {
                        Text(change > 0 ? "+\(change)" : "\(change)")
                            .font(.system(size: 12.5, weight: .semibold).monospacedDigit())
                            .foregroundStyle(change > 0 ? Color(hex: 0x6FCF97) : Color(hex: 0xE57373))
                    }
                }
                Chart {
                    ForEach(Array(rating.history.enumerated()), id: \.offset) { i, point in
                        LineMark(x: .value("Game", i), y: .value("Rating", point.value))
                            .interpolationMethod(.catmullRom)
                            .foregroundStyle(theme.metal)
                    }
                }
                .chartXAxis(.hidden)
                .chartYAxis(.hidden)
                .chartYScale(domain: .automatic(includesZero: false))
                .frame(height: 36)
                Text("\(rating.games) rated game\(rating.games == 1 ? "" : "s")\(rating.provisional ? " · settling" : "")")
                    .font(.system(size: 11)).foregroundStyle(theme.muted)
            } else {
                Text("—").font(DuoFont.clock(36, weight: .light)).foregroundStyle(theme.faint)
                Text("Play a rated \(speed.rawValue.lowercased()) game against the engine to start a rating.")
                    .font(.system(size: 11)).foregroundStyle(theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, minHeight: 168, alignment: .topLeading)
        .glass(theme, radius: 22)
    }

    // MARK: Summary

    private var summary: some View {
        HStack(spacing: 12) {
            stat(value: "\(stats.overall.wins)–\(stats.overall.draws)–\(stats.overall.losses)", label: "Won, drawn, lost")
            stat(value: stats.overall.games == 0 ? "—" : "\(stats.overall.percent)%", label: "Score")
            stat(value: streakText, label: stats.streak < 0 ? "Losing run" : "Winning run")
            stat(value: stats.bestWin?.name ?? "—", label: stats.bestWin.map { "Best win · \($0.ratingText)" } ?? "Best win", serif: stats.bestWin != nil)
        }
    }

    private var streakText: String {
        stats.streak == 0 ? "—" : "\(abs(stats.streak))"
    }

    private func stat(value: String, label: String, serif: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: value).font(serif ? DuoFont.serif(24) : DuoFont.clock(22, weight: .regular)).foregroundStyle(theme.text).lineLimit(1).minimumScaleFactor(0.6)
            Text(label).font(.system(size: 10.5)).foregroundStyle(theme.muted).lineLimit(2)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glass(theme, radius: 18)
    }

    // MARK: Opponents

    private var opponents: some View {
        VStack(spacing: 8) {
            ForEach(Opponent.all) { opponent in
                let tally = stats.byOpponent[opponent.id] ?? RecordStats.Tally()
                HStack(spacing: 12) {
                    Text(opponent.initial)
                        .font(DuoFont.serif(17))
                        .foregroundStyle(theme.metal)
                        .frame(width: 32, height: 32)
                        .background(Circle().fill(theme.panel).overlay(Circle().strokeBorder(theme.metal.opacity(0.5), lineWidth: 1)))
                    VStack(alignment: .leading, spacing: 1) {
                        Text(opponent.name).font(DuoFont.serif(18)).foregroundStyle(theme.text)
                        Text(opponent.ratingText).font(.system(size: 10.5).monospacedDigit()).foregroundStyle(theme.muted)
                    }
                    .frame(width: 92, alignment: .leading)
                    resultBar(tally)
                    Text(tally.games == 0 ? "Not played" : "\(tally.wins)–\(tally.draws)–\(tally.losses)")
                        .font(.system(size: 13, weight: .semibold).monospacedDigit())
                        .foregroundStyle(tally.games == 0 ? theme.faint : theme.text)
                        .frame(width: 76, alignment: .trailing)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .glass(theme, radius: 18)
            }
        }
    }

    /// Wins in the theme's metal, draws in a soft grey, losses in a deep tone.
    private func resultBar(_ tally: RecordStats.Tally) -> some View {
        GeometryReader { proxy in
            let total = max(1, tally.games)
            HStack(spacing: 2) {
                if tally.games == 0 {
                    Capsule().fill(theme.muted.opacity(0.15))
                } else {
                    if tally.wins > 0 { Capsule().fill(theme.metalGradient).frame(width: proxy.size.width * CGFloat(tally.wins) / CGFloat(total)) }
                    if tally.draws > 0 { Capsule().fill(theme.muted.opacity(0.45)).frame(width: proxy.size.width * CGFloat(tally.draws) / CGFloat(total)) }
                    if tally.losses > 0 { Capsule().fill(theme.muted.opacity(0.18)).frame(width: proxy.size.width * CGFloat(tally.losses) / CGFloat(total)) }
                }
            }
        }
        .frame(height: 6)
    }

    // MARK: Head to head

    private var headToHead: some View {
        VStack(spacing: 8) {
            ForEach(Array(stats.headToHead.enumerated()), id: \.offset) { _, pair in
                HStack {
                    Text(pair.names).font(DuoFont.serif(18)).foregroundStyle(theme.text)
                    Spacer()
                    Text("\(formatPoints(pair.tally.points)) – \(formatPoints(Double(pair.tally.games) - pair.tally.points))")
                        .font(.system(size: 14, weight: .semibold).monospacedDigit())
                        .foregroundStyle(theme.metal)
                    Text("\(pair.tally.games) game\(pair.tally.games == 1 ? "" : "s")")
                        .font(.system(size: 11)).foregroundStyle(theme.muted)
                        .frame(width: 66, alignment: .trailing)
                }
                .padding(14)
                .glass(theme, radius: 18)
            }
        }
    }

    private func formatPoints(_ p: Double) -> String {
        let whole = Int(p)
        if p.truncatingRemainder(dividingBy: 1) == 0 { return "\(whole)" }
        return whole == 0 ? "½" : "\(whole)½"
    }
}

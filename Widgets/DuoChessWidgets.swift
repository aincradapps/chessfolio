import ActivityKit
import SwiftUI
import WidgetKit

@main
struct DuoChessWidgets: WidgetBundle {
    var body: some Widget {
        GameLiveActivity()
        DailyPuzzleWidget()
        DuoClockLiveActivity()
    }
}

struct DuoClockLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: DuoClockAttributes.self) { context in
            HStack {
                Text(context.state.activeSide)
                    .font(.headline)
                Spacer()
                clock(context.state)
                    .font(.title2.monospacedDigit())
            }
            .padding()
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Text(context.state.activeSide)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    clock(context.state)
                        .monospacedDigit()
                }
                DynamicIslandExpandedRegion(.bottom) {
                    Text("Move \(context.state.moveNumber)")
                }
            } compactLeading: {
                Text(String(context.state.activeSide.prefix(1)))
            } compactTrailing: {
                clock(context.state)
                    .monospacedDigit()
                    .frame(maxWidth: 48)
            } minimal: {
                Text(String(context.state.activeSide.prefix(1)))
            }
        }
    }

    private func clock(_ state: DuoClockAttributes.ContentState) -> Text {
        Text(timerInterval: state.clockStart...state.clockEnd, countsDown: true)
    }
}

// MARK: Game in progress

private let champagne = Color(red: 0.86, green: 0.74, blue: 0.53)
private let night = Color(red: 0.06, green: 0.06, blue: 0.09)

struct GameLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: GameActivityAttributes.self) { context in
            lockScreen(context.attributes, context.state)
                .activityBackgroundTint(night.opacity(0.92))
                .activitySystemActionForegroundColor(champagne)
                .widgetURL(URL(string: "duochess://continue"))
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    side(context.attributes.whiteName, context.state.whiteTime, white: true, active: context.state.whiteToMove)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    side(context.attributes.blackName, context.state.blackTime, white: false, active: !context.state.whiteToMove)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    HStack {
                        Text(context.state.turn).font(.system(size: 14, weight: .semibold)).foregroundStyle(champagne)
                        Spacer()
                        if let last = context.state.lastMove {
                            Text(last).font(.system(size: 13, design: .serif).italic()).foregroundStyle(.white.opacity(0.7))
                        }
                        Text("Paused").font(.system(size: 11, weight: .medium)).foregroundStyle(.white.opacity(0.5))
                    }
                }
            } compactLeading: {
                kingDot(white: context.state.whiteToMove)
            } compactTrailing: {
                Text(context.state.whiteToMove ? context.state.whiteTime : context.state.blackTime)
                    .font(.system(size: 13, weight: .semibold).monospacedDigit())
                    .foregroundStyle(champagne)
            } minimal: {
                kingDot(white: context.state.whiteToMove)
            }
            .widgetURL(URL(string: "duochess://continue"))
            .keylineTint(champagne)
        }
    }

    private func lockScreen(_ a: GameActivityAttributes, _ s: GameActivityAttributes.ContentState) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                HStack(spacing: 0) {
                    Text("Chess").font(.system(size: 15, design: .serif)).foregroundStyle(.white)
                    Text("Folio").font(.system(size: 15, design: .serif).italic()).foregroundStyle(champagne)
                }
                Text(a.timeControl).font(.system(size: 11)).foregroundStyle(.white.opacity(0.5))
                Spacer()
                Label("Paused", systemImage: "pause.fill").font(.system(size: 11, weight: .medium)).foregroundStyle(.white.opacity(0.6))
            }
            HStack(spacing: 12) {
                side(a.whiteName, s.whiteTime, white: true, active: s.whiteToMove)
                Spacer()
                side(a.blackName, s.blackTime, white: false, active: !s.whiteToMove)
            }
            HStack {
                Text(s.turn).font(.system(size: 14, weight: .semibold)).foregroundStyle(champagne)
                Spacer()
                if let last = s.lastMove {
                    Text("Last: \(last)").font(.system(size: 13, design: .serif).italic()).foregroundStyle(.white.opacity(0.7))
                }
            }
        }
        .padding(16)
    }

    private func side(_ name: String, _ time: String, white: Bool, active: Bool) -> some View {
        HStack(spacing: 8) {
            kingDot(white: white)
            VStack(alignment: .leading, spacing: 1) {
                Text(name).font(.system(size: 13, design: .serif)).foregroundStyle(.white.opacity(0.85)).lineLimit(1)
                Text(time).font(.system(size: 20, weight: active ? .semibold : .light).monospacedDigit())
                    .foregroundStyle(active ? champagne : .white.opacity(0.6))
            }
        }
    }

    private func kingDot(white: Bool) -> some View {
        Text(white ? "\u{2654}" : "\u{265A}")
            .font(.system(size: 15))
            .foregroundStyle(white ? Color.white : champagne)
            .frame(width: 22, height: 22)
            .background(Circle().fill(white ? Color.white.opacity(0.15) : Color.black.opacity(0.6)))
            .overlay(Circle().strokeBorder(champagne.opacity(0.6), lineWidth: 0.75))
    }
}

// MARK: Daily puzzle

struct DailyPuzzleEntry: TimelineEntry {
    let date: Date
    let puzzle: DailyPuzzles.Entry?
}

struct DailyPuzzleProvider: TimelineProvider {
    func placeholder(in context: Context) -> DailyPuzzleEntry { DailyPuzzleEntry(date: Date(), puzzle: DailyPuzzles.all.first) }

    func getSnapshot(in context: Context, completion: @escaping (DailyPuzzleEntry) -> Void) {
        completion(DailyPuzzleEntry(date: Date(), puzzle: DailyPuzzles.entry()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<DailyPuzzleEntry>) -> Void) {
        let now = Date()
        let midnight = Calendar.current.startOfDay(for: now.addingTimeInterval(86_400)).addingTimeInterval(5)
        let entries = [DailyPuzzleEntry(date: now, puzzle: DailyPuzzles.entry(on: now)),
                       DailyPuzzleEntry(date: midnight, puzzle: DailyPuzzles.entry(on: midnight))]
        completion(Timeline(entries: entries, policy: .atEnd))
    }
}

struct DailyPuzzleWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "DailyPuzzle", provider: DailyPuzzleProvider()) { entry in
            DailyPuzzleWidgetView(entry: entry)
                .containerBackground(for: .widget) {
                    LinearGradient(colors: [Color(red: 0.08, green: 0.08, blue: 0.13), night], startPoint: .top, endPoint: .bottom)
                }
                .widgetURL(URL(string: "duochess://daily"))
        }
        .configurationDisplayName("Daily puzzle")
        .description("Today's ChessFolio puzzle. Tap to solve it.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

struct DailyPuzzleWidgetView: View {
    let entry: DailyPuzzleEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        if let p = entry.puzzle {
            switch family {
            case .systemSmall:
                VStack(spacing: 6) {
                    MiniBoard(fen: p.fen, flipped: !p.youPlayWhite)
                    HStack(spacing: 4) {
                        Text("Daily").font(.system(size: 11, weight: .semibold)).foregroundStyle(champagne)
                        Spacer(minLength: 2)
                        Text(p.youPlayWhite ? "White to play" : "Black to play").font(.system(size: 10)).foregroundStyle(.white.opacity(0.65))
                    }
                }
            case .systemMedium:
                HStack(spacing: 14) {
                    MiniBoard(fen: p.fen, flipped: !p.youPlayWhite)
                    details(p)
                }
            default:
                VStack(alignment: .leading, spacing: 12) {
                    header
                    MiniBoard(fen: p.fen, flipped: !p.youPlayWhite)
                    HStack {
                        Text(p.youPlayWhite ? "White to play" : "Black to play").font(.system(size: 15, weight: .semibold)).foregroundStyle(.white)
                        Spacer()
                        Text("Rated \(p.rating)").font(.system(size: 13, weight: .medium).monospacedDigit()).foregroundStyle(champagne)
                    }
                }
            }
        } else {
            Text("No puzzle today").foregroundStyle(.white.opacity(0.6))
        }
    }

    private var header: some View {
        HStack(spacing: 0) {
            Text("Chess").font(.system(size: 15, design: .serif)).foregroundStyle(.white)
            Text("Folio").font(.system(size: 15, design: .serif).italic()).foregroundStyle(champagne)
            Spacer()
            Text("DAILY PUZZLE").font(.system(size: 9, weight: .semibold)).tracking(1.6).foregroundStyle(.white.opacity(0.55))
        }
    }

    private func details(_ p: DailyPuzzles.Entry) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("DAILY PUZZLE").font(.system(size: 9, weight: .semibold)).tracking(1.6).foregroundStyle(.white.opacity(0.55))
            Text(p.youPlayWhite ? "White to play" : "Black to play").font(.system(size: 19, design: .serif)).foregroundStyle(.white)
            Text("Find the best move").font(.system(size: 12)).foregroundStyle(.white.opacity(0.65))
            Spacer(minLength: 0)
            Text("Rated \(p.rating)").font(.system(size: 12, weight: .semibold).monospacedDigit()).foregroundStyle(champagne)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}


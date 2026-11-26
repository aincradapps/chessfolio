import SwiftUI

/// Settings › Theme: each theme shown as a small live board.
struct ThemePickerView: View {
    @Binding var selection: String
    @Environment(\.dismiss) private var dismiss
    @State private var preview = GameModel(fen: "r1bqk2r/pppp1ppp/2n2n2/2b1p3/2B1P3/2N2N2/PPPP1PPP/R1BQK2R w KQkq - 6 5")

    @State private var measured: CGFloat = 0
    @AppStorage("sound") private var sound = true
    @AppStorage("haptics") private var haptics = true
    private var width: CGFloat { forcedWidth ?? measured }
    private var wide: Bool { width > 700 }
    /// Used by snapshots, which have no onAppear.
    var forcedWidth: CGFloat?

    private var current: DuoTheme { DuoTheme(rawValue: selection) ?? .midnight }

    var body: some View {
        GeometryReader { proxy in
        ZStack {
            ThemeBackground(theme: current)
            let content = VStack(alignment: .leading, spacing: 14) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("CHESSFOLIO").font(DuoFont.label()).tracking(2.2).foregroundStyle(current.muted)
                            Text("Settings").font(DuoFont.serif(32)).foregroundStyle(current.text)
                        }
                        Spacer()
                        Button { dismiss() } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(current.text)
                                .frame(width: 34, height: 34)
                                .glass(current, radius: 17)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.bottom, 6)
                    Text("THEME").font(DuoFont.label()).tracking(2.2).foregroundStyle(current.muted)
                    if wide {
                        HStack(alignment: .top, spacing: 16) {
                            ForEach(DuoTheme.allCases) { theme in card(theme) }
                        }
                    } else {
                        ForEach(DuoTheme.allCases) { theme in
                            row(theme)
                        }
                    }
                    Text("SOUND AND HAPTICS").font(DuoFont.label()).tracking(2.2).foregroundStyle(current.muted)
                        .padding(.top, 10)
                    VStack(spacing: 4) {
                        Toggle(isOn: $sound) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Sounds").font(.system(size: 14, weight: .medium)).foregroundStyle(current.text)
                                Text("Wooden clicks for moves, a bell for check, a tick when your time runs low. The silent switch mutes them.")
                                    .font(.system(size: 11.5)).foregroundStyle(current.muted)
                            }
                        }
                        Divider().overlay(current.panelStroke)
                        Toggle(isOn: $haptics) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Haptics").font(.system(size: 14, weight: .medium)).foregroundStyle(current.text)
                                Text("A tap for each move, firmer for captures and check.")
                                    .font(.system(size: 11.5)).foregroundStyle(current.muted)
                            }
                        }
                    }
                    .tint(current.metal)
                    .padding(16)
                    .glass(current, radius: 20)
                    if !DuoDevice.shared.isDuo { duoCard }
                    aboutCard
                }
                .padding(24)
            if Snapshots.active { content } else { ScrollView { content }.scrollBounceBehavior(.basedOnSize) }
        }
        .onAppear { measured = proxy.size.width }
        .onChange(of: proxy.size.width) { _, w in measured = w }
        }
        .preferredColorScheme(current.colorScheme)
        .animation(.smooth(duration: 0.35), value: selection)
    }

    @Environment(\.openPage) private var openPage

    private var version: String {
        let v = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        let b = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? ""
        return "\(v) (\(b))"
    }

    /// Version, privacy in one line, and the licences.
    private var aboutCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("ABOUT").font(DuoFont.label()).tracking(2.2).foregroundStyle(current.muted).padding(.top, 10)
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    DuoWordmark(theme: current, size: 20)
                    Spacer()
                    Text(verbatim: version).font(.system(size: 12).monospacedDigit()).foregroundStyle(current.muted)
                }
                Text("Everything stays on your iPhone: games, puzzles, reviews and recordings. ChessFolio has no account and collects no data.")
                    .font(.system(size: 12.5)).foregroundStyle(current.muted)
                    .fixedSize(horizontal: false, vertical: true)
                Divider().overlay(current.panelStroke)
                Button { openPage(.licences) } label: {
                    HStack {
                        Text("Licences and credits").font(.system(size: 14, weight: .medium)).foregroundStyle(current.text)
                        Spacer()
                        Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold)).foregroundStyle(current.muted)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .padding(16)
            .glass(current, radius: 20)
        }
    }

    /// On other iPhones: what the fold adds. A quiet note, never a prompt.
    private var duoCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("EVEN BETTER ON IPHONE DUO").font(DuoFont.label()).tracking(2.2).foregroundStyle(current.muted)
                .padding(.top, 10)
            VStack(alignment: .leading, spacing: 10) {
                Text("ChessFolio was designed around the fold. On iPhone Duo it also:")
                    .font(.system(size: 13)).foregroundStyle(current.text)
                    .fixedSize(horizontal: false, vertical: true)
                ForEach([
                    ("book.pages", "Opens like a travel set, with the fold between the d and e files"),
                    ("rectangle.split.2x1", "Turns into a study, the engine's lines beside the board, when half folded"),
                    ("arrow.left.arrow.right", "Passes to the other player when you close it"),
                    ("person.2.wave.2", "Shows a live board to a spectator on the outer screen"),
                    ("tent", "Lets two engines play in tent mode"),
                ], id: \.1) { item in
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: item.0).font(.system(size: 13, weight: .medium)).foregroundStyle(current.metal)
                            .frame(width: 20)
                        Text(item.1).font(.system(size: 12.5)).foregroundStyle(current.muted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glass(current, radius: 20)
        }
    }

    /// The unfolded screen: three tall cards side by side, each with a large board.
    private func card(_ theme: DuoTheme) -> some View {
        let chosen = theme == current
        let board = min(200, (width - 48 - 32) / 3 - 66)
        return Button {
            selection = theme.rawValue
        } label: {
            VStack(alignment: .leading, spacing: 14) {
                BoardView(model: preview, theme: theme, size: board, interactive: false)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 10)
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(theme.name).font(DuoFont.serif(23)).foregroundStyle(theme.text).lineLimit(1).minimumScaleFactor(0.8)
                        Text(theme.subtitle).font(.system(size: 12)).foregroundStyle(theme.muted).fixedSize(horizontal: false, vertical: true)
                        if theme == .midnight {
                            Text("DEFAULT").font(DuoFont.label(9)).tracking(1.6).foregroundStyle(theme.metal)
                        }
                    }
                    Spacer(minLength: 0)
                    check(theme, chosen)
                }
            }
            .padding(18)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .background { tile(theme, chosen) }
        }
        .buttonStyle(.plain)
    }

    private func check(_ theme: DuoTheme, _ chosen: Bool) -> some View {
        ZStack {
            Circle().strokeBorder(theme.muted.opacity(0.5), lineWidth: 1.5)
            if chosen {
                Circle().fill(theme.metalGradient)
                Image(systemName: "checkmark").font(.system(size: 11, weight: .heavy)).foregroundStyle(theme.onMetal)
            }
        }
        .frame(width: 24, height: 24)
    }

    private func tile(_ theme: DuoTheme, _ chosen: Bool) -> some View {
        RoundedRectangle(cornerRadius: 24, style: .continuous)
            .fill(theme.ground)
            .overlay {
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .fill(RadialGradient(colors: [theme.glows.0, .clear], center: .topLeading, startRadius: 0, endRadius: 260))
            }
            .overlay {
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .strokeBorder(chosen ? theme.metal : theme.panelStroke, lineWidth: chosen ? 1.5 : 1)
            }
            .shadow(color: chosen ? theme.metal.opacity(0.2) : .clear, radius: 18)
    }

    private func row(_ theme: DuoTheme) -> some View {
        let chosen = theme == current
        return Button {
            selection = theme.rawValue
        } label: {
            HStack(spacing: 18) {
                BoardView(model: preview, theme: theme, size: 96, interactive: false)
                    .padding(.top, 6)
                VStack(alignment: .leading, spacing: 6) {
                    Text(theme.name).font(DuoFont.serif(23)).foregroundStyle(theme.text)
                        .lineLimit(2).fixedSize(horizontal: false, vertical: true)
                    Text(theme.subtitle).font(.system(size: 12)).foregroundStyle(theme.muted)
                    if theme == .midnight {
                        Text("DEFAULT").font(DuoFont.label(9)).tracking(1.6).foregroundStyle(theme.metal)
                    }
                }
                Spacer(minLength: 0)
                ZStack {
                    Circle().strokeBorder(theme.muted.opacity(0.5), lineWidth: 1.5)
                    if chosen {
                        Circle().fill(theme.metalGradient)
                        Image(systemName: "checkmark").font(.system(size: 11, weight: .heavy)).foregroundStyle(theme.onMetal)
                    }
                }
                .frame(width: 24, height: 24)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background {
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .fill(theme.ground)
                    .overlay {
                        RoundedRectangle(cornerRadius: 24, style: .continuous)
                            .fill(RadialGradient(colors: [theme.glows.0, .clear], center: .topLeading, startRadius: 0, endRadius: 260))
                    }
                    .overlay {
                        RoundedRectangle(cornerRadius: 24, style: .continuous)
                            .strokeBorder(chosen ? theme.metal : theme.panelStroke, lineWidth: chosen ? 1.5 : 1)
                    }
                    .shadow(color: chosen ? theme.metal.opacity(0.2) : .clear, radius: 18)
            }
        }
        .buttonStyle(.plain)
    }
}

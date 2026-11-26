import SwiftUI

/// A small rendered piece, standing on its base, for captured-piece rows and figurine notation.
struct PieceIcon: View {
    let theme: DuoTheme
    let piece: Piece
    var height: CGFloat = 16

    var body: some View {
        // In each sprite the piece's base sits 86% of the way down and the tallest piece fills about two-thirds.
        let s = height / 0.66
        // Icons use a shadowless render: a cast shadow only makes sense on the board.
        Image("icon-\(theme.rawValue)-\(piece.key)")
            .resizable()
            .interpolation(.high)
            .frame(width: s, height: s)
            .offset(y: height / 2 - 0.36 * s)
            .frame(width: height * 0.62, height: height)
            // A hairline rim keeps ebony pieces visible on dark panels, and ivory ones on light panels.
            .shadow(color: rim, radius: 0.6)
            .accessibilityHidden(true)
    }

    private var rim: Color {
        if theme.isLight { return piece.white ? Color(hex: 0x5A4030).opacity(0.6) : .clear }
        return piece.white ? .clear : .white.opacity(0.3)
    }
}

/// The pieces a player has taken, grouped by kind, with the material lead.
struct CapturedRow: View {
    let theme: DuoTheme
    let pieces: [Piece]
    let advantage: Int
    var height: CGFloat = 17

    var body: some View {
        HStack(spacing: 5) {
            let groups = Dictionary(grouping: pieces, by: \.kind)
            ForEach([Piece.Kind.queen, .rook, .bishop, .knight, .pawn], id: \.self) { kind in
                if let group = groups[kind] {
                    HStack(spacing: -height * 0.3) {
                        ForEach(Array(group.enumerated()), id: \.offset) { _, piece in
                            PieceIcon(theme: theme, piece: piece, height: height)
                        }
                    }
                }
            }
            if advantage > 0 {
                Text("+\(advantage)")
                    .font(.system(size: height * 0.68, weight: .semibold, design: .serif).monospacedDigit())
                    .foregroundStyle(theme.metal)
            }
            if pieces.isEmpty {
                Text("No captures")
                    .font(.system(size: height * 0.62, weight: .medium))
                    .foregroundStyle(theme.faint)
            }
        }
        .frame(height: height)
        .animation(.spring(response: 0.4, dampingFraction: 0.8), value: pieces.count)
    }
}

/// A player's name, status, clock and captured pieces. The side to move is lit in the theme's metal.
struct PlayerCard: View {
    let theme: DuoTheme
    let white: Bool
    let name: String
    let detail: String
    let timeText: String
    let active: Bool
    var engine: Opponent? = nil
    var thinking = false
    var captured: [Piece] = []
    var advantage = 0
    var clockSize: CGFloat = 34
    var horizontal = false

    var body: some View {
        Group {
            if horizontal {
                HStack(spacing: 12) {
                    avatar
                    VStack(alignment: .leading, spacing: 5) {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text(name).font(DuoFont.serif(19)).foregroundStyle(theme.text)
                            status
                        }
                        CapturedRow(theme: theme, pieces: captured, advantage: advantage, height: 21)
                    }
                    Spacer(minLength: 4)
                    clock
                }
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 10) {
                        avatar
                        VStack(alignment: .leading, spacing: 2) {
                            Text(name).font(DuoFont.serif(19)).foregroundStyle(theme.text).lineLimit(1)
                            status
                        }
                    }
                    clock
                    CapturedRow(theme: theme, pieces: captured, advantage: advantage, height: 21)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(14)
        .glass(theme, active: active)
        .animation(.easeInOut(duration: 0.25), value: active)
    }

    private var status: some View {
        HStack(spacing: 5) {
            if thinking { ThinkingDots(color: theme.metal) }
            Text(detail)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(active || thinking ? theme.metal : theme.muted)
                .lineLimit(1)
        }
    }

    private var avatar: some View {
        ZStack {
            Circle()
                .fill(white
                      ? AnyShapeStyle(LinearGradient(colors: [Color(hex: 0xFBF6EC), Color(hex: 0xD9CCB4)], startPoint: .top, endPoint: .bottom))
                      : AnyShapeStyle(RadialGradient(colors: [Color(hex: 0x2A2C38), Color(hex: 0x0B0C12)], center: .init(x: 0.35, y: 0.3), startRadius: 0, endRadius: 22)))
            Circle().strokeBorder(theme.metal.opacity(0.55), lineWidth: 1)
            if let engine {
                Text(engine.initial)
                    .font(DuoFont.serif(19))
                    .foregroundStyle(white ? Color(hex: 0x8E6A35) : theme.metal)
            } else {
                Image(systemName: white ? "crown" : "crown.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(white ? Color(hex: 0x8E6A35) : theme.metal)
            }
        }
        .frame(width: 34, height: 34)
    }

    @ViewBuilder private var clock: some View {
        let text = Text(timeText)
            .font(DuoFont.clock(clockSize, weight: active ? .regular : .light))
            .tracking(-1)
        if active {
            text.foregroundStyle(theme.clockGradient)
        } else {
            text.foregroundStyle(theme.muted)
        }
    }
}

/// Three soft dots that pulse while the engine thinks.
struct ThinkingDots: View {
    let color: Color

    var body: some View {
        TimelineView(.animation) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            HStack(spacing: 2.5) {
                ForEach(0..<3, id: \.self) { i in
                    Circle()
                        .fill(color)
                        .frame(width: 4, height: 4)
                        .opacity(0.3 + 0.7 * max(0, sin((t * 4) - Double(i) * 0.8)))
                }
            }
        }
    }
}

/// One move in figurine notation: a small rendered piece in place of the letter, set in a serif.
struct MoveCell: View {
    let theme: DuoTheme
    let san: String
    let white: Bool
    var current = false
    var size: CGFloat = 14

    var body: some View {
        let (kind, rest) = Self.split(san)
        HStack(spacing: 1) {
            if let kind {
                PieceIcon(theme: theme, piece: Piece(kind: kind, white: white), height: size * 1.6)
            }
            Text(rest)
                .font(.system(size: size, weight: current ? .semibold : .medium, design: .serif))
                .foregroundStyle(current ? (theme.isLight ? Color(hex: 0x8E5038) : theme.metalLight) : theme.text.opacity(0.9))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .padding(.horizontal, 5)
        .padding(.vertical, 2)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Self.spoken(san, white: white))
        .background {
            if current {
                Capsule()
                    .fill(theme.metal.opacity(0.16))
                    .overlay(Capsule().strokeBorder(theme.metal.opacity(0.65), lineWidth: 1))
            }
        }
    }

    /// A move read aloud: "Nxf3+" is "White knight takes f3, check".
    static func spoken(_ san: String, white: Bool) -> String {
        let side = white ? "White" : "Black"
        if san.hasPrefix("O-O-O") { return "\(side) castles queenside" + (san.contains("+") ? ", check" : "") }
        if san.hasPrefix("O-O") { return "\(side) castles kingside" + (san.contains("+") ? ", check" : "") }
        let names: [Character: String] = ["K": "king", "Q": "queen", "R": "rook", "B": "bishop", "N": "knight"]
        var text = san
        var piece = "pawn"
        if let f = text.first, let n = names[f] { piece = n; text.removeFirst() }
        let mate = text.contains("#"), check = text.contains("+")
        text = text.replacingOccurrences(of: "+", with: "").replacingOccurrences(of: "#", with: "")
        var promotion = ""
        if let eq = text.firstIndex(of: "=") {
            let p = text[text.index(after: eq)...]
            promotion = ", promotes to " + (p.first.flatMap { names[$0] } ?? "queen")
            text = String(text[..<eq])
        }
        let parts = text.split(separator: "x", omittingEmptySubsequences: false)
        let body = parts.count == 2 ? "\(parts[0].isEmpty ? "" : "from \(parts[0]) ")takes \(parts[1])" : "to \(text)"
        return "\(side) \(piece) \(body)\(promotion)\(mate ? ", checkmate" : check ? ", check" : "")"
    }

    /// Splits a move into its piece and the rest: "Nxf3+" becomes a knight and "×f3+", "e4" a pawn and "e4",
    /// and castling a king and "O-O". Every move shows a piece.
    static func split(_ san: String) -> (Piece.Kind?, String) {
        var text = san.replacingOccurrences(of: "x", with: "×")
        if san.hasPrefix("O-") { return (.king, text) }
        guard let first = text.first else { return (nil, text) }
        if "KQRBN".contains(first) {
            text.removeFirst()
            return (Piece.Kind(rawValue: Character(first.lowercased())), text)
        }
        return (.pawn, text)
    }
}

/// The game's moves in numbered pairs, newest at the bottom, on soft alternating rows.
struct MoveList: View {
    let theme: DuoTheme
    let sans: [String]
    /// In a narrow column the black move sits under the white one instead of beside it.
    var compact = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("MOVES").font(DuoFont.label()).tracking(2.2).foregroundStyle(theme.muted)
                Spacer()
                if !sans.isEmpty {
                    Text("\((sans.count + 1) / 2)").font(DuoFont.serif(15, italic: true)).foregroundStyle(theme.faint)
                }
            }
            if Snapshots.active {
                rows
                Spacer(minLength: 0)
            } else {
                ScrollViewReader { reader in
                    ScrollView(showsIndicators: false) { rows }
                        .onChange(of: sans.count) { _, count in
                            withAnimation { reader.scrollTo(max(0, (count - 1) / 2), anchor: .bottom) }
                        }
                }
            }
        }
    }

    private var rows: some View {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        ForEach(0..<((sans.count + 1) / 2), id: \.self) { i in
                            HStack(alignment: .top, spacing: 2) {
                                Text("\(i + 1)")
                                    .font(DuoFont.serif(14, italic: true))
                                    .foregroundStyle(theme.faint)
                                    .frame(width: 18, alignment: .leading)
                                    .padding(.top, 3)
                                if compact {
                                    VStack(alignment: .leading, spacing: 2) {
                                        cell(2 * i)
                                        if 2 * i + 1 < sans.count { cell(2 * i + 1) }
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                } else {
                                    cell(2 * i).frame(maxWidth: .infinity, alignment: .leading)
                                    cell(2 * i + 1).frame(maxWidth: .infinity, alignment: .leading)
                                }
                            }
                            .padding(.horizontal, 4)
                            .padding(.vertical, 3)
                            .background(RoundedRectangle(cornerRadius: 8).fill(i % 2 == 0 ? theme.panel : .clear))
                            .id(i)
                        }
                        if sans.isEmpty {
                            Text("White to begin")
                                .font(DuoFont.serif(15, italic: true))
                                .foregroundStyle(theme.faint)
                                .padding(.top, 4)
                        }
                    }
    }

    @ViewBuilder private func cell(_ index: Int) -> some View {
        if index < sans.count {
            MoveCell(theme: theme, san: sans[index], white: index % 2 == 0, current: index == sans.count - 1, size: 13)
        } else {
            Color.clear.frame(height: 18)
        }
    }
}

/// The last few moves in one line, for small screens.
struct MoveStrip: View {
    let theme: DuoTheme
    let sans: [String]

    var body: some View {
        HStack(spacing: 4) {
            let start = max(0, sans.count - 4)
            ForEach(start..<sans.count, id: \.self) { i in
                if i % 2 == 0 || i == start {
                    Text(i % 2 == 0 ? "\(i / 2 + 1)." : "\(i / 2 + 1)…")
                        .font(DuoFont.serif(15, italic: true))
                        .foregroundStyle(theme.faint)
                        .padding(.leading, i == start ? 0 : 10)
                }
                MoveCell(theme: theme, san: sans[i], white: i % 2 == 0, current: i == sans.count - 1, size: 13.5)
            }
            if sans.isEmpty {
                Text("White to begin").font(DuoFont.serif(15, italic: true)).foregroundStyle(theme.faint)
            }
        }
        .lineLimit(1)
    }
}

/// A round frosted button for the trailing toolbar.
struct ToolButton: View {
    let theme: DuoTheme
    let symbol: String
    var accent = false
    var label: String? = nil
    /// What VoiceOver says when no label is shown.
    var name: String? = nil
    let action: () -> Void

    var body: some View {
        Button(action: action) { face }
            .buttonStyle(.plain)
            .accessibilityLabel(label ?? name ?? "")
    }

    var face: some View {
        VStack(spacing: 5) {
            Image(systemName: symbol)
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(accent ? theme.metal : theme.text)
                .frame(width: 46, height: 46)
                .glass(theme, radius: 23)
            if let label {
                Text(label).font(.system(size: 10, weight: .medium)).foregroundStyle(theme.muted).lineLimit(1).fixedSize()
            }
        }
        .contentShape(Rectangle())
    }
}

/// Shown over the board when the game ends.
struct ResultCard: View {
    let theme: DuoTheme
    let title: String
    let detail: String
    let rematch: () -> Void
    let newGame: () -> Void

    var body: some View {
        VStack(spacing: 10) {
            Text(detail.uppercased())
                .font(DuoFont.label(11))
                .tracking(2.4)
                .foregroundStyle(theme.metal)
                .multilineTextAlignment(.center)
            Text(title)
                .font(DuoFont.serif(34))
                .multilineTextAlignment(.center)
                .foregroundStyle(theme.text)
            HStack(spacing: 10) {
                Button(action: rematch) {
                    Text("Rematch")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(theme.onMetal)
                        .padding(.horizontal, 24)
                        .frame(height: 46)
                        .background(Capsule().fill(theme.metalGradient))
                        .shadow(color: theme.metal.opacity(0.35), radius: 14, y: 6)
                }
                Button(action: newGame) {
                    Text("New game")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(theme.text)
                        .padding(.horizontal, 22)
                        .frame(height: 46)
                        .background(Capsule().strokeBorder(theme.metal.opacity(0.6), lineWidth: 1))
                }
            }
            .buttonStyle(.plain)
            .padding(.top, 6)
        }
        .padding(.horizontal, 30)
        .padding(.vertical, 24)
        .background {
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .fill(.ultraThinMaterial)
                .overlay(RoundedRectangle(cornerRadius: 28, style: .continuous).strokeBorder(theme.metal.opacity(0.5), lineWidth: 1))
        }
        .environment(\.colorScheme, theme.colorScheme)
        .transition(.scale(scale: 0.92).combined(with: .opacity))
    }
}

/// Shown on the outer display while a Hand-off game is being passed across.
struct HandoffCard: View {
    let theme: DuoTheme
    let name: String
    /// True on the outer display, once the phone has been closed.
    var closed = false
    let playHere: () -> Void

    var body: some View {
        VStack(spacing: 10) {
            Text("HAND-OFF").font(DuoFont.label(11)).tracking(2.4).foregroundStyle(theme.metal)
            Text("Over to \(name)").font(DuoFont.serif(28)).foregroundStyle(theme.text).multilineTextAlignment(.center)
            Text(closed ? "The clocks wait until you open the phone." : "Close the phone and pass it across. Both clocks wait.")
                .font(.system(size: 13)).foregroundStyle(theme.muted).multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            Button(action: playHere) {
                Text(closed ? "Play on this screen" : "\(name): start my clock")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(theme.text)
                    .padding(.horizontal, 20)
                    .frame(height: 40)
                    .background(Capsule().strokeBorder(theme.metal.opacity(0.6), lineWidth: 1))
            }
            .buttonStyle(.plain)
            .padding(.top, 4)
        }
        .padding(.horizontal, 26)
        .padding(.vertical, 22)
        .background {
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .fill(.ultraThinMaterial)
                .overlay(RoundedRectangle(cornerRadius: 28, style: .continuous).strokeBorder(theme.metal.opacity(0.5), lineWidth: 1))
        }
        .environment(\.colorScheme, theme.colorScheme)
        .transition(.scale(scale: 0.92).combined(with: .opacity))
    }
}

/// Shown over the board while the game is paused.
struct PausedCard: View {
    let theme: DuoTheme
    let resume: () -> Void

    var body: some View {
        VStack(spacing: 12) {
            Text("PAUSED").font(DuoFont.label(11)).tracking(2.4).foregroundStyle(theme.metal)
            Text("The clocks are stopped").font(DuoFont.serif(26)).foregroundStyle(theme.text)
            Button(action: resume) {
                Label("Resume", systemImage: "play.fill")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(theme.onMetal)
                    .padding(.horizontal, 26)
                    .frame(height: 46)
                    .background(Capsule().fill(theme.metalGradient))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 30)
        .padding(.vertical, 24)
        .background {
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .fill(.ultraThinMaterial)
                .overlay(RoundedRectangle(cornerRadius: 28, style: .continuous).strokeBorder(theme.metal.opacity(0.5), lineWidth: 1))
        }
        .environment(\.colorScheme, theme.colorScheme)
        .transition(.scale(scale: 0.92).combined(with: .opacity))
    }
}

import CoreText
import SwiftUI

/// The three DuoChess themes. Each one changes the board, frame, metal and room together.
enum DuoTheme: String, CaseIterable, Identifiable {
    case midnight, emerald, atelier

    var id: String { rawValue }

    var name: String {
        switch self {
        case .midnight: "Midnight Champagne"
        case .emerald: "Emerald Salon"
        case .atelier: "Ivory Atelier"
        }
    }

    var subtitle: String {
        switch self {
        case .midnight: "Black lacquer, rosewood, champagne gold"
        case .emerald: "Green lacquer, walnut and oak, brass"
        case .atelier: "Ivory lacquer, mahogany, rose gold"
        }
    }

    var isLight: Bool { self == .atelier }
    var colorScheme: ColorScheme { isLight ? .light : .dark }

    var boardImage: String { "board-\(rawValue)" }
    func pieceImage(_ piece: Piece) -> String { "piece-\(rawValue)-\(piece.key)" }

    // MARK: Colours

    var ground: Color {
        switch self {
        case .midnight: Color(hex: 0x05060B)
        case .emerald: Color(hex: 0x03120D)
        case .atelier: Color(hex: 0xF4EFE7)
        }
    }

    /// Two soft glows that light the room.
    var glows: (Color, Color) {
        switch self {
        case .midnight: (Color(hex: 0x403A8C).opacity(0.34), Color(hex: 0x18626C).opacity(0.26))
        case .emerald: (Color(hex: 0x1E6E54).opacity(0.42), Color(hex: 0xCFAA62).opacity(0.12))
        case .atelier: (Color(hex: 0xD7A48C).opacity(0.24), Color(hex: 0xE9DCC6).opacity(0.6))
        }
    }

    var metal: Color {
        switch self {
        case .midnight: Color(hex: 0xE3C38A)
        case .emerald: Color(hex: 0xCFAA62)
        case .atelier: Color(hex: 0xB07C63)
        }
    }

    var metalGradient: LinearGradient {
        let stops: [Color] = switch self {
        case .midnight: [Color(hex: 0xF3DDAE), Color(hex: 0xC9A063), Color(hex: 0x8E6A35)]
        case .emerald: [Color(hex: 0xEBD29A), Color(hex: 0xCFAA62), Color(hex: 0x8A6A2E)]
        case .atelier: [Color(hex: 0xEBC3AE), Color(hex: 0xC99A82), Color(hex: 0x93624C)]
        }
        return LinearGradient(colors: stops, startPoint: .top, endPoint: .bottom)
    }

    var metalLight: Color {
        switch self {
        case .midnight: Color(hex: 0xF3DDAE)
        case .emerald: Color(hex: 0xEBD29A)
        case .atelier: Color(hex: 0xE7B39A)
        }
    }

    /// The running clock. On the light theme it is a deep rose so it reads on pale cards.
    var clockGradient: LinearGradient {
        isLight
            ? LinearGradient(colors: [Color(hex: 0xA9674C), Color(hex: 0x7A4430)], startPoint: .top, endPoint: .bottom)
            : metalGradient
    }

    /// Text drawn on top of the metal gradient.
    var onMetal: Color { Color(hex: 0x1A140C) }

    var text: Color { isLight ? Color(hex: 0x1C1A18) : self == .emerald ? Color(hex: 0xF1EADB) : Color(hex: 0xF3EDE2) }
    var muted: Color {
        switch self {
        case .midnight: Color(hex: 0x9EA3B5)
        case .emerald: Color(hex: 0x9DB3A9)
        case .atelier: Color(hex: 0x7A7168)
        }
    }
    var faint: Color { muted.opacity(0.6) }

    var panel: Color { isLight ? .white.opacity(0.75) : .white.opacity(0.045) }
    var panelStroke: Color { isLight ? .black.opacity(0.07) : .white.opacity(0.09) }

    /// The lacquer frame around the board.
    var frame: [Color] {
        switch self {
        case .midnight: [Color(hex: 0x1A1A22), Color(hex: 0x08080B), Color(hex: 0x121218)]
        case .emerald: [Color(hex: 0x12392F), Color(hex: 0x06170F), Color(hex: 0x0E2C23)]
        case .atelier: [Color(hex: 0xF7F2EA), Color(hex: 0xDED5C7), Color(hex: 0xEEE7DC)]
        }
    }

    var coordOnLight: Color { Color(hex: 0x7A5532) }
    var coordOnDark: Color { Color(hex: 0xF0D9AC) }
}

extension Color {
    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
}

/// Cormorant Garamond for names and titles. It ships inside the app, so it is registered at launch.
enum DuoFont {
    static func register() {
        for name in ["CormorantGaramond-Medium", "CormorantGaramond-MediumItalic", "CormorantGaramond-SemiBold"] {
            if let url = Bundle.main.url(forResource: name, withExtension: "ttf") {
                CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
            }
        }
    }

    static func serif(_ size: CGFloat, italic: Bool = false, bold: Bool = true) -> Font {
        .custom(italic ? "CormorantGaramond-MediumItalic" : bold ? "CormorantGaramond-SemiBold" : "CormorantGaramond-Medium", size: size)
    }

    static func clock(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight).monospacedDigit()
    }

    static func label(_ size: CGFloat = 10) -> Font {
        .system(size: size, weight: .semibold)
    }
}

/// The room behind everything: the theme's ground with two soft glows, and faint stars at night.
struct ThemeBackground: View {
    let theme: DuoTheme

    var body: some View {
        GeometryReader { proxy in
            let s = proxy.size
            ZStack {
                theme.ground
                RadialGradient(colors: [theme.glows.0, .clear], center: UnitPoint(x: 0.18, y: 0.15), startRadius: 0, endRadius: max(s.width, s.height) * 0.6)
                RadialGradient(colors: [theme.glows.1, .clear], center: UnitPoint(x: 0.88, y: 0.9), startRadius: 0, endRadius: max(s.width, s.height) * 0.55)
                RadialGradient(colors: [theme.metal.opacity(theme.isLight ? 0.05 : 0.07), .clear], center: .center, startRadius: 0, endRadius: min(s.width, s.height) * 0.5)
                if theme == .midnight {
                    Canvas { context, size in
                        var rng = SeededRandom(seed: 7)
                        for _ in 0..<70 {
                            let x = rng.next() * size.width, y = rng.next() * size.height
                            let r = 0.4 + rng.next() * 0.8
                            context.fill(Path(ellipseIn: CGRect(x: x, y: y, width: r, height: r)), with: .color(.white.opacity(0.15 + rng.next() * 0.35)))
                        }
                    }
                }
            }
        }
        .ignoresSafeArea()
    }
}

struct SeededRandom {
    private var state: UInt64
    init(seed: UInt64) { state = seed &* 0x9E3779B97F4A7C15 | 1 }
    mutating func next() -> Double {
        state ^= state << 13; state ^= state >> 7; state ^= state << 17
        return Double(state % 10_000) / 10_000
    }
}

/// A frosted card in the theme's colours.
struct GlassPanel: ViewModifier {
    let theme: DuoTheme
    var radius: CGFloat = 22
    var active = false

    func body(content: Content) -> some View {
        content
            .background {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(active
                          ? AnyShapeStyle(LinearGradient(colors: [theme.metal.opacity(0.20), theme.metal.opacity(0.05)], startPoint: .topLeading, endPoint: .bottomTrailing))
                          : AnyShapeStyle(theme.panel))
                    .overlay {
                        RoundedRectangle(cornerRadius: radius, style: .continuous)
                            .strokeBorder(active ? theme.metal.opacity(0.6) : theme.panelStroke, lineWidth: 1)
                    }
                    .shadow(color: active ? theme.metal.opacity(0.18) : .clear, radius: 18)
            }
    }
}

extension View {
    func glass(_ theme: DuoTheme, radius: CGFloat = 22, active: Bool = false) -> some View {
        modifier(GlassPanel(theme: theme, radius: radius, active: active))
    }
}

/// The app's name, always set the same way: "Chess" in the serif, "Folio" in italic gold.
struct DuoWordmark: View {
    let theme: DuoTheme
    var size: CGFloat = 18

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            Text("Chess").font(DuoFont.serif(size)).foregroundStyle(theme.text)
            Text("Folio").font(DuoFont.serif(size, italic: true)).foregroundStyle(theme.metalGradient)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("ChessFolio")
    }
}

extension View {
    /// Applies a function to this view, to split long modifier chains.
    func apply<V: View>(@ViewBuilder _ transform: (Self) -> V) -> V { transform(self) }
}

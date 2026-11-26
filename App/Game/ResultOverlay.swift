import SwiftUI

/// The end of a game, staged: a win throws gold confetti while the winner's king rises in a halo,
/// a loss tips your king over, and a draw brings the two kings together.
struct ResultOverlay: View {
    enum Kind { case win, loss, draw }

    let theme: DuoTheme
    let kind: Kind
    /// The colour of the king that stars in the scene: the winner's, or yours when you lose.
    let kingWhite: Bool
    let title: String
    let detail: String
    let rematch: () -> Void
    let newGame: () -> Void
    let viewBoard: () -> Void
    var home: (() -> Void)? = nil
    /// Snapshots show the finished scene; the app plays it from the start.
    var previewStage = 0
    var review: (() -> Void)? = nil

    @State private var stage = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var shown: Int { max(stage, previewStage) }
    @State private var started = Date(timeIntervalSinceNow: -1.6)

    var body: some View {
        ZStack {
            // A veil over the game, deeper for a loss.
            Rectangle()
                .fill(theme.ground.opacity(kind == .loss ? 0.82 : 0.7))
                .background(.ultraThinMaterial)
                .ignoresSafeArea()
                .opacity(shown >= 1 ? 1 : 0)

            if kind == .win && !reduceMotion {
                Confetti(theme: theme, started: started)
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
            }

            VStack(spacing: 14) {
                hero
                    .frame(height: 210)
                Text(detail.uppercased())
                    .font(DuoFont.label(11))
                    .tracking(3)
                    .foregroundStyle(theme.metal)
                    .opacity(shown >= 2 ? 1 : 0)
                Text(title)
                    .font(DuoFont.serif(54))
                    .foregroundStyle(kind == .win ? AnyShapeStyle(theme.metalGradient) : AnyShapeStyle(theme.text))
                    .shadow(color: kind == .win ? theme.metal.opacity(0.45) : .clear, radius: 18)
                    .scaleEffect(shown >= 2 ? 1 : 0.8)
                    .opacity(shown >= 2 ? 1 : 0)
                buttons
                    .opacity(shown >= 3 ? 1 : 0)
                    .offset(y: shown >= 3 ? 0 : 12)
            }
            .padding(30)
        }
        .onAppear(perform: play)
        .sensoryFeedback(trigger: shown >= 2) { _, now in
            guard now, Sounds.hapticsEnabled else { return nil }
            return kind == .win ? .success : kind == .loss ? .warning : .impact(weight: .medium)
        }
    }

    // MARK: The king

    @ViewBuilder private var hero: some View {
        switch kind {
        case .win:
            ZStack {
                // A slow golden halo behind the winner's king.
                Circle()
                    .fill(RadialGradient(colors: [theme.metal.opacity(0.55), theme.metal.opacity(0)], center: .center, startRadius: 4, endRadius: 120))
                    .frame(width: 220, height: 220)
                    .scaleEffect(shown >= 1 ? 1 : 0.3)
                    .opacity(shown >= 1 ? 1 : 0)
                TimelineView(.animation) { context in
                    let t = context.date.timeIntervalSince(started)
                    Circle()
                        .strokeBorder(AngularGradient(colors: [theme.metalLight, .clear, theme.metal, .clear, theme.metalLight], center: .center), lineWidth: 2)
                        .frame(width: 190, height: 190)
                        .rotationEffect(.degrees(t * 40))
                        .opacity(shown >= 1 ? 0.8 : 0)
                }
                king(kingWhite, height: 130)
                    .offset(y: shown >= 1 ? 0 : 60)
                    .scaleEffect(shown >= 1 ? 1 : 0.6)
                    .opacity(shown >= 1 ? 1 : 0)
            }
        case .loss:
            // Your king tips over and comes to rest.
            king(kingWhite, height: 130)
                .rotationEffect(.degrees(shown >= 2 ? -78 : 0), anchor: UnitPoint(x: 0.5, y: 0.92))
                .offset(x: shown >= 2 ? 44 : 0, y: shown >= 2 ? -6 : 0)
                .opacity(shown >= 1 ? 1 : 0)
                .saturation(shown >= 2 ? 0.6 : 1)
        case .draw:
            HStack(spacing: shown >= 1 ? 6 : 140) {
                king(true, height: 120)
                king(false, height: 120)
            }
            .opacity(shown >= 1 ? 1 : 0)
        }
    }

    private func king(_ white: Bool, height: CGFloat) -> some View {
        PieceIcon(theme: theme, piece: Piece(kind: .king, white: white), height: height)
            .shadow(color: .black.opacity(0.35), radius: 12, y: 10)
    }

    private var buttons: some View {
        VStack(spacing: 12) {
            HStack(spacing: 10) {
                Button(action: rematch) {
                    Text("Rematch")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(theme.onMetal)
                        .padding(.horizontal, 28)
                        .frame(height: 48)
                        .background(Capsule().fill(theme.metalGradient))
                        .shadow(color: theme.metal.opacity(0.4), radius: 16, y: 6)
                }
                Button(action: newGame) {
                    Text("New game")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(theme.text)
                        .padding(.horizontal, 24)
                        .frame(height: 48)
                        .background(Capsule().strokeBorder(theme.metal.opacity(0.6), lineWidth: 1))
                }
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 22) { links }
                VStack(spacing: 12) { links }
            }
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder private var links: some View {
        if let review {
            Button(action: review) {
                Label("Review the game", systemImage: "chart.xyaxis.line")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(theme.metal)
            }
        }
        Button(action: viewBoard) {
            Label("See the final position", systemImage: "eye")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(theme.muted)
        }
        if let home {
            Button(action: home) {
                Label("Home", systemImage: "house")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(theme.muted)
            }
        }
    }

    private func play() {
        started = Date()
        withAnimation(.spring(response: 0.7, dampingFraction: 0.72)) { stage = 1 }
        withAnimation(.spring(response: kind == .loss ? 1.1 : 0.6, dampingFraction: kind == .loss ? 0.62 : 0.75).delay(0.55)) { stage = 2 }
        withAnimation(.smooth(duration: 0.5).delay(1.3)) { stage = 3 }
    }
}

/// Gold, ivory and ebony confetti that bursts from the top and drifts down over about four seconds.
struct Confetti: View {
    let theme: DuoTheme
    let started: Date

    private struct Flake {
        let x: Double, delay: Double, speed: Double, sway: Double, phase: Double
        let spin: Double, size: Double, colour: Int, round: Bool
    }

    private let flakes: [Flake] = {
        var rng = SeededRandom(seed: 42)
        return (0..<150).map { _ in
            Flake(x: rng.next(), delay: rng.next() * 0.9, speed: 0.55 + rng.next() * 0.6, sway: 10 + rng.next() * 30,
                  phase: rng.next() * 6.3, spin: (rng.next() - 0.5) * 12, size: 5 + rng.next() * 7,
                  colour: Int(rng.next() * 4), round: rng.next() < 0.25)
        }
    }()

    var body: some View {
        TimelineView(.animation) { context in
            let t = context.date.timeIntervalSince(started)
            Canvas { gc, size in
                let colours: [Color] = [theme.metalLight, theme.metal, Color(hex: 0xF6EEDD), Color(hex: 0x24222A)]
                for f in flakes {
                    let local = t - f.delay
                    guard local > 0 else { continue }
                    let y = -20 + local * f.speed * size.height * 0.45 + 0.5 * 90 * local * local
                    guard y < size.height + 20 else { continue }
                    let x = f.x * size.width + sin(local * 2.4 + f.phase) * f.sway
                    let fade = max(0, min(1, 4.6 - local))
                    var g = gc
                    g.opacity = fade
                    g.translateBy(x: x, y: y)
                    g.rotate(by: .radians(local * f.spin))
                    // A flat flake turning in the air: its width breathes.
                    let w = f.size * (0.35 + 0.65 * abs(cos(local * 3 + f.phase)))
                    let rect = CGRect(x: -w / 2, y: -f.size * 0.3, width: w, height: f.size * 0.6)
                    let shape = f.round ? Path(ellipseIn: CGRect(x: -f.size / 3, y: -f.size / 3, width: f.size / 1.5, height: f.size / 1.5)) : Path(rect)
                    g.fill(shape, with: .color(colours[f.colour]))
                }
            }
        }
    }
}

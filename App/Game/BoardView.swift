import SwiftUI

/// The rendered wood board in its lacquer frame, with 3D piece sprites that slide between squares.
/// `size` is the width of the 64 squares; the frame adds `BoardView.frameWidth(for:)` on each side.
struct BoardView: View {
    enum Fold { case none, vertical, horizontal }

    let model: GameModel
    let theme: DuoTheme
    let size: CGFloat
    var fold: Fold = .none
    var interactive = true
    /// Bump this to make the pieces rise and settle, as when the phone opens.
    var rise = 0

    @State private var risen = true

    @State private var dragFrom: Int?
    @State private var dragOffset: CGSize = .zero

    // The board render covers ±4.105 squares from the centre; the squares are ±4.
    private static let inlayRatio: CGFloat = 0.105 / 8
    /// Where a piece's base sits inside its square, from the top (0.5 is the exact centre).
    private static let baseLine: CGFloat = 0.54

    static func frameWidth(for size: CGFloat) -> CGFloat {
        (size * inlayRatio + max(9, size / 28)).rounded()
    }

    /// How far the back-rank pieces rise above the top edge of the squares.
    static func overhang(for size: CGFloat) -> CGFloat { size / 8 * 0.5 }

    private var sq: CGFloat { size / 8 }
    private var frameWidth: CGFloat { Self.frameWidth(for: size) }

    var body: some View {
        let outer = size + frameWidth * 2
        ZStack {
            frame(outer)
            ZStack(alignment: .topLeading) {
                Group {
                    surface
                    markers
                    pieceLayer
                }
                .accessibilityHidden(true)
                promotionPicker
                accessibilityGrid
            }
            .frame(width: size, height: size, alignment: .topLeading)
            .contentShape(Rectangle())
            .gesture(input, including: interactive ? .all : .subviews)
        }
        .frame(width: outer, height: outer)
        .onChange(of: rise) { _, _ in
            var t = Transaction()
            t.disablesAnimations = true
            withTransaction(t) { risen = false }
            DispatchQueue.main.async { risen = true }
        }
    }

    // MARK: VoiceOver

    /// One VoiceOver element per square, named like "e4, white knight". Double-tap selects a piece
    /// or moves the selected one there, just as a tap does.
    private var accessibilityGrid: some View {
        let sq = size / 8
        let targets = Set(model.targets)
        return ZStack(alignment: .topLeading) {
            ForEach(0..<64, id: \.self) { s in
                let row = model.flipped ? 7 - Square.row(s) : Square.row(s)
                let file = model.flipped ? 7 - Square.file(s) : Square.file(s)
                Color.clear
                    .frame(width: sq, height: sq)
                    .contentShape(Rectangle())
                    .accessibilityElement()
                    .accessibilityLabel(Self.spoken(s, model.position.board[s]))
                    .accessibilityValue(model.selected == s ? "Selected" : targets.contains(s) ? "Can move here" : "")
                    .accessibilityAddTraits(interactive ? .isButton : [])
                    .accessibilityAction { if interactive { model.tap(s) } }
                    .offset(x: CGFloat(file) * sq, y: CGFloat(row) * sq)
            }
        }
        .allowsHitTesting(false)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Chessboard")
    }

    static func spoken(_ s: Int, _ piece: Piece?) -> String {
        let name = Square.name(s)
        guard let piece else { return name }
        let kind: String
        switch piece.kind {
        case .pawn: kind = "pawn"
        case .knight: kind = "knight"
        case .bishop: kind = "bishop"
        case .rook: kind = "rook"
        case .queen: kind = "queen"
        case .king: kind = "king"
        }
        return "\(name), \(piece.white ? "white" : "black") \(kind)"
    }

    // MARK: Frame and surface

    /// A lacquered moulding: a raised outer bevel, a sheen across the lacquer, a recessed gold inlay
    /// around the squares, gold corner studs, and the coordinates engraved in gold on the frame.
    private func frame(_ outer: CGFloat) -> some View {
        let radius = (frameWidth * 0.55).rounded()
        let inlayBox = size + size * Self.inlayRatio * 2 + 5
        let gold = AngularGradient(colors: [theme.metalLight, theme.metal, theme.metal.opacity(0.55), theme.metalLight, theme.metal, theme.metal.opacity(0.55), theme.metalLight], center: .center)
        let dark = theme.isLight ? Color.black.opacity(0.18) : Color.black.opacity(0.55)
        return ZStack {
            // Body of the frame, with a soft drop shadow onto the table.
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(LinearGradient(colors: theme.frame, startPoint: .topLeading, endPoint: .bottomTrailing))
                .shadow(color: .black.opacity(theme.isLight ? 0.22 : 0.65), radius: 28, y: 20)
                .shadow(color: .black.opacity(theme.isLight ? 0.10 : 0.35), radius: 4, y: 2)
            // Lacquer sheen: a broad diagonal highlight.
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(LinearGradient(stops: [
                    .init(color: .white.opacity(theme.isLight ? 0.55 : 0.13), location: 0),
                    .init(color: .white.opacity(0), location: 0.38),
                    .init(color: .white.opacity(0), location: 0.62),
                    .init(color: .white.opacity(theme.isLight ? 0.25 : 0.05), location: 1),
                ], startPoint: .topLeading, endPoint: .bottomTrailing))
            // Raised outer edge: lit from the top, shaded below.
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .strokeBorder(LinearGradient(colors: [.white.opacity(theme.isLight ? 0.9 : 0.32), .white.opacity(0.04), dark], startPoint: .top, endPoint: .bottom), lineWidth: 1.5)
            RoundedRectangle(cornerRadius: max(2, radius - 4), style: .continuous)
                .strokeBorder(LinearGradient(colors: [dark, .white.opacity(theme.isLight ? 0.6 : 0.12)], startPoint: .top, endPoint: .bottom), lineWidth: 1)
                .padding(4)
            // Recessed gold inlay framing the squares.
            RoundedRectangle(cornerRadius: 3)
                .strokeBorder(dark, lineWidth: 1)
                .frame(width: inlayBox + 4, height: inlayBox + 4)
            RoundedRectangle(cornerRadius: 2.5)
                .strokeBorder(gold, lineWidth: max(1.5, size / 220))
                .frame(width: inlayBox, height: inlayBox)
                .shadow(color: theme.metal.opacity(0.35), radius: 2)
            corners(outer, gold: gold)
            engravedCoordinates(outer)
        }
        .frame(width: outer, height: outer)
    }

    private func corners(_ outer: CGFloat, gold: AngularGradient) -> some View {
        let stud = max(4, frameWidth * 0.22)
        let inset = frameWidth * 0.5
        return ZStack {
            ForEach(0..<4, id: \.self) { i in
                let x = i % 2 == 0 ? inset : outer - inset
                let y = i < 2 ? inset : outer - inset
                Rectangle()
                    .fill(theme.metalGradient)
                    .frame(width: stud, height: stud)
                    .rotationEffect(.degrees(45))
                    .shadow(color: .black.opacity(0.4), radius: 1, y: 0.5)
                    .position(x: x, y: y)
            }
        }
        .frame(width: outer, height: outer)
        .allowsHitTesting(false)
    }

    /// Files along the bottom rail, ranks along the left rail, in the theme's metal.
    private func engravedCoordinates(_ outer: CGFloat) -> some View {
        let files = Array("abcdefgh")
        let fontSize = max(6.5, frameWidth * 0.42)
        let font = Font.system(size: fontSize, weight: .semibold, design: .serif)
        let rail = frameWidth * 0.5 - size * Self.inlayRatio * 0.5
        return ZStack {
            ForEach(0..<8, id: \.self) { i in
                let rank = model.flipped ? i + 1 : 8 - i
                Text("\(rank)")
                    .font(font)
                    .foregroundStyle(theme.metalGradient)
                    .shadow(color: .black.opacity(theme.isLight ? 0.15 : 0.6), radius: 0.5, y: 0.5)
                    .position(x: rail, y: frameWidth + (CGFloat(i) + 0.5) * sq)
                let file = model.flipped ? files[7 - i] : files[i]
                Text(String(file).uppercased())
                    .font(font)
                    .foregroundStyle(theme.metalGradient)
                    .shadow(color: .black.opacity(theme.isLight ? 0.15 : 0.6), radius: 0.5, y: 0.5)
                    .position(x: frameWidth + (CGFloat(i) + 0.5) * sq, y: outer - rail)
            }
        }
        .frame(width: outer, height: outer)
        .opacity(frameWidth >= 14 ? 1 : 0)
        .allowsHitTesting(false)
    }

    private var surface: some View {
        let inlay = size * Self.inlayRatio
        return ZStack(alignment: .topLeading) {
            Image(theme.boardImage)
                .resizable()
                .interpolation(.high)
                .frame(width: size + inlay * 2, height: size + inlay * 2)
                .rotationEffect(model.flipped ? .degrees(180) : .zero)
                .offset(x: -inlay, y: -inlay)
            // The squares sit slightly below the frame: a soft inner shadow along the edges.
            Rectangle()
                .strokeBorder(Color.black.opacity(theme.isLight ? 0.25 : 0.5), lineWidth: max(2, size / 160))
                .blur(radius: max(2, size / 150))
            if fold != .none { foldLine }
        }
        .frame(width: size, height: size, alignment: .topLeading)
        .clipShape(RoundedRectangle(cornerRadius: 2))
    }

    private var foldLine: some View {
        let line = LinearGradient(colors: [.white.opacity(0.12), .white.opacity(0.75), .white.opacity(0.12)],
                                  startPoint: fold == .vertical ? .top : .leading,
                                  endPoint: fold == .vertical ? .bottom : .trailing)
        return Rectangle()
            .fill(line)
            .frame(width: fold == .vertical ? 1.5 : size, height: fold == .vertical ? size : 1.5)
            .offset(x: fold == .vertical ? size / 2 - 0.75 : 0, y: fold == .vertical ? 0 : size / 2 - 0.75)
            .shadow(color: .white.opacity(0.25), radius: 3)
            .allowsHitTesting(false)
    }

    // MARK: Highlights

    private func origin(_ s: Int) -> CGPoint {
        let col = model.flipped ? 7 - Square.file(s) : Square.file(s)
        let row = model.flipped ? 7 - Square.row(s) : Square.row(s)
        return CGPoint(x: CGFloat(col) * sq, y: CGFloat(row) * sq)
    }

    private func square(at point: CGPoint) -> Int? {
        let col = Int(floor(point.x / sq)), row = Int(floor(point.y / sq))
        guard (0..<8).contains(col), (0..<8).contains(row) else { return nil }
        return model.flipped ? (7 - row) * 8 + (7 - col) : row * 8 + col
    }

    private var markers: some View {
        ZStack(alignment: .topLeading) {
            if let last = model.lastMove {
                ForEach([last.from, last.to], id: \.self) { s in
                    Rectangle()
                        .fill(LinearGradient(colors: [theme.metalLight.opacity(0.55), theme.metal.opacity(0.38)], startPoint: .top, endPoint: .bottom))
                        .overlay(Rectangle().strokeBorder(theme.metalLight.opacity(0.9), lineWidth: 1.5))
                        .shadow(color: theme.metal.opacity(0.5), radius: 6)
                        .frame(width: sq, height: sq)
                        .offset(x: origin(s).x, y: origin(s).y)
                }
            }
            if let king = model.checkedKing {
                Rectangle()
                    .fill(RadialGradient(colors: [Color(hex: 0xFF5A4E).opacity(0.85), Color(hex: 0xFF5A4E).opacity(0)], center: .center, startRadius: 0, endRadius: sq * 0.62))
                    .frame(width: sq, height: sq)
                    .offset(x: origin(king).x, y: origin(king).y)
            }
            if let pm = model.premove {
                ForEach([pm.from, pm.to], id: \.self) { s in
                    Rectangle()
                        .fill(Color(hex: 0x5B7BD6).opacity(0.42))
                        .overlay(Rectangle().strokeBorder(Color(hex: 0x9FB4F0).opacity(0.9), lineWidth: 1.5))
                        .frame(width: sq, height: sq)
                        .offset(x: origin(s).x, y: origin(s).y)
                }
            }
            if let s = model.selected {
                Rectangle()
                    .fill(theme.metal.opacity(0.30))
                    .overlay(Rectangle().strokeBorder(theme.metal, lineWidth: 2))
                    .frame(width: sq, height: sq)
                    .offset(x: origin(s).x, y: origin(s).y)
            }
            ForEach(model.targets, id: \.self) { s in
                Group {
                    if model.position.board[s] != nil {
                        Circle().strokeBorder(theme.metal.opacity(0.85), lineWidth: sq * 0.07)
                            .frame(width: sq * 0.92, height: sq * 0.92)
                    } else {
                        Circle()
                            .fill(theme.metal.opacity(0.75))
                            .frame(width: sq * 0.26, height: sq * 0.26)
                            .shadow(color: .black.opacity(0.35), radius: 2, y: 1)
                    }
                }
                .frame(width: sq, height: sq)
                .offset(x: origin(s).x, y: origin(s).y)
            }
        }
        .allowsHitTesting(false)
    }

    // MARK: Pieces

    private var pieceLayer: some View {
        let w = sq * 1.9
        return ZStack(alignment: .topLeading) {
            ForEach(model.pieces) { item in
                let o = origin(item.square)
                let row = o.y / sq
                let dragging = dragFrom == item.square
                Image(theme.pieceImage(item.piece))
                    .resizable()
                    .interpolation(.high)
                    .frame(width: w, height: w)
                    .scaleEffect(dragging ? 1.12 : (model.selected == item.square ? 1.04 : 1), anchor: .init(x: 0.5, y: 0.75))
                    .offset(x: o.x + sq * 0.5 - w * 0.5 + (dragging ? dragOffset.width : 0),
                            y: o.y + sq * Self.baseLine - w * 0.707 + (dragging ? dragOffset.height - sq * 0.15 : 0))
                    .zIndex(dragging ? 100 : Double(row))
                    .offset(y: risen ? 0 : -sq * 0.8)
                    .scaleEffect(risen ? 1 : 0.92, anchor: .bottom)
                    .opacity(risen ? 1 : 0)
                    .animation(.spring(response: 0.6, dampingFraction: 0.68).delay(0.05 + Double(7 - row) * 0.045), value: risen)
                    .transition(.opacity.combined(with: .scale(scale: 0.85)))
            }
        }
        .frame(width: size, height: size, alignment: .topLeading)
        .allowsHitTesting(false)
    }

    // MARK: Promotion

    @ViewBuilder private var promotionPicker: some View {
        if let pending = model.pendingPromotion, let pawn = model.position.board[pending.from] {
            let o = origin(pending.to)
            // The choices run from the promotion square towards the middle of the board.
            let down = o.y < size / 2
            ZStack(alignment: .topLeading) {
                Rectangle()
                    .fill(Color.black.opacity(0.45))
                    .frame(width: size, height: size)
                    .onTapGesture { withAnimation(.smooth(duration: 0.2)) { model.cancelPromotion() } }
                ForEach(Array([Piece.Kind.queen, .rook, .bishop, .knight].enumerated()), id: \.offset) { i, kind in
                    Button {
                        withAnimation(.spring(response: 0.34, dampingFraction: 0.82)) { model.promote(to: kind) }
                    } label: {
                        ZStack {
                            Circle()
                                .fill(theme.isLight ? Color.white : Color(hex: 0x15161D))
                                .overlay(Circle().strokeBorder(theme.metalGradient, lineWidth: 1.5))
                                .shadow(color: .black.opacity(0.5), radius: 8, y: 4)
                                .padding(sq * 0.05)
                            PieceIcon(theme: theme, piece: Piece(kind: kind, white: pawn.white), height: sq * 0.72)
                        }
                        .frame(width: sq, height: sq)
                    }
                    .buttonStyle(.plain)
                    .offset(x: o.x, y: o.y + CGFloat(down ? i : -i) * sq)
                }
            }
            .transition(.opacity)
        }
    }

    // MARK: Input

    private var input: some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .local)
            .onChanged { value in
                guard let start = square(at: value.startLocation) else { return }
                let far = hypot(value.translation.width, value.translation.height) > sq * 0.25
                if dragFrom == nil, far, model.canPickUp(start) {
                    dragFrom = start
                    model.selected = start
                }
                if dragFrom != nil { dragOffset = value.translation }
            }
            .onEnded { value in
                defer { dragFrom = nil; dragOffset = .zero }
                if let from = dragFrom {
                    if let to = square(at: value.location), model.canMove(from: from, to: to) {
                        var t = Transaction(); t.disablesAnimations = true
                        withTransaction(t) { model.play(from: from, to: to) }
                    }
                    return
                }
                if let s = square(at: value.location) {
                    withAnimation(.spring(response: 0.34, dampingFraction: 0.82)) { model.tap(s) }
                }
            }
    }
}

import SwiftUI

let widgetChampagne = Color(red: 0.86, green: 0.74, blue: 0.53)

/// A flat board from a FEN, drawn with the Midnight Champagne wood and piece icons.
struct MiniBoard: View {
    let fen: String
    let flipped: Bool

    private var squares: [String?] {
        var out: [String?] = []
        let placement = fen.split(separator: " ").first ?? ""
        for ch in placement where ch != "/" {
            if let n = ch.wholeNumberValue { out += Array(repeating: nil, count: n) }
            else { out.append((ch.isUppercase ? "w" : "b") + ch.lowercased()) }
        }
        return out.count == 64 ? out : Array(repeating: nil, count: 64)
    }

    var body: some View {
        GeometryReader { proxy in
            let side = min(proxy.size.width, proxy.size.height)
            let sq = side / 8
            let inlay = side * 0.105 / 8
            let cells = squares
            ZStack(alignment: .topLeading) {
                Image("board-midnight")
                    .resizable()
                    .frame(width: side + inlay * 2, height: side + inlay * 2)
                    .rotationEffect(flipped ? .degrees(180) : .zero)
                    .offset(x: -inlay, y: -inlay)
                ForEach(0..<64, id: \.self) { i in
                    if let key = cells[i] {
                        let shown = flipped ? 63 - i : i
                        Image("icon-midnight-\(key)")
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .frame(width: sq * 1.12, height: sq * 1.12)
                            .position(x: (CGFloat(shown % 8) + 0.5) * sq, y: (CGFloat(shown / 8) + 0.5) * sq)
                    }
                }
            }
            .frame(width: side, height: side)
            .clipShape(RoundedRectangle(cornerRadius: 3))
            .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(widgetChampagne.opacity(0.7), lineWidth: 1))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .aspectRatio(1, contentMode: .fit)
    }
}

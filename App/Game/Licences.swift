import SwiftUI

/// Where DuoChess comes from: Stockfish under GPLv3 (and so DuoChess's own code), the Lichess data,
/// the typeface, and the art, which stays the author's.
struct LicencesView: View {
    let theme: DuoTheme
    @Environment(\.dismiss) private var dismiss

    /// Where the source code for this version is published.
    static let sourceURL = URL(string: "https://github.com/aincradapps/chessfolio")!

    private struct Credit: Identifiable {
        let id = UUID()
        let title: String
        let licence: String
        let body: String
        var link: URL? = nil
    }

    private var credits: [Credit] {[
        Credit(title: "ChessFolio", licence: "GNU GPL v3",
               body: "ChessFolio's code is free software under the GNU General Public License, version 3. You may use, study, share and change it under that licence. The full source for this version is published online.",
               link: Self.sourceURL),
        Credit(title: "Stockfish 18", licence: "GNU GPL v3",
               body: "The chess engine behind every opponent, analysis line and review. Copyright the Stockfish developers.",
               link: URL(string: "https://stockfishchess.org")),
        Credit(title: "Openings and puzzles", licence: "CC0",
               body: "Opening names and the 45,798 puzzles come from the Lichess open database, released into the public domain.",
               link: URL(string: "https://database.lichess.org")),
        Credit(title: "Cormorant Garamond", licence: "SIL Open Font License 1.1",
               body: "The typeface for the ChessFolio wordmark, names and moves. Copyright Christian Thalmann.",
               link: URL(string: "https://github.com/CatharsisFonts/Cormorant")),
        Credit(title: "Pieces, boards, icon and sounds", licence: "All rights reserved",
               body: "The 3D chess set, boards, home images, app icon and sounds were made for ChessFolio. Copyright Vijay Penumarti. They are not covered by the GPL."),
    ]}

    var body: some View {
        ZStack {
            ThemeBackground(theme: theme)
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("SETTINGS").font(DuoFont.label()).tracking(2.2).foregroundStyle(theme.muted)
                            Text("Licences and credits").font(DuoFont.serif(30)).foregroundStyle(theme.text)
                        }
                        Spacer()
                        Button { dismiss() } label: {
                            Image(systemName: "xmark").font(.system(size: 14, weight: .semibold)).foregroundStyle(theme.text)
                                .frame(width: 36, height: 36).glass(theme, radius: 18)
                        }
                        .buttonStyle(.plain)
                    }
                    ForEach(credits) { c in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(alignment: .firstTextBaseline) {
                                Text(c.title).font(DuoFont.serif(20)).foregroundStyle(theme.text)
                                Spacer()
                                Text(c.licence).font(.system(size: 11, weight: .semibold)).foregroundStyle(theme.metal)
                            }
                            Text(c.body).font(.system(size: 12.5)).foregroundStyle(theme.muted)
                                .fixedSize(horizontal: false, vertical: true)
                            if let link = c.link {
                                Link(link.host() ?? link.absoluteString, destination: link)
                                    .font(.system(size: 12.5, weight: .medium)).foregroundStyle(theme.metal)
                            }
                        }
                        .padding(16)
                        .frame(maxWidth: 720, alignment: .leading)
                        .glass(theme, radius: 20)
                    }
                }
                .padding(24)
                .frame(maxWidth: .infinity)
            }
        }
        .preferredColorScheme(theme.colorScheme)
    }
}

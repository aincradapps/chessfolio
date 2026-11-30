# ChessFolio

A chess app for iPhone, designed for iPhone Duo. Hand-finished 3D chess sets,
eight Stockfish opponents, two-player hand-off, puzzles, full game review with an on-device coach,
and, on iPhone Duo, a board that opens like a book.

[Download ChessFolio on the App Store](https://apps.apple.com/app/id6839809940)

## Licences

- **Code:** GNU General Public License v3 (see `LICENSE`). This covers everything in `App/`,
  `Shared/`, `Widgets/`, `Engine/Bridge/`, `Engine/BridgeTests/` and `Tools/`.
- **Stockfish 18** in `Engine/Stockfish/`: GNU GPL v3, unmodified, by the Stockfish developers.
- **Art and sounds:** all rights reserved. See `ASSETS.md`.
- **Data:** the Lichess openings and puzzles are CC0. Cormorant Garamond is under the SIL Open Font License.

## Build

1. Run `Tools/fetch_networks.sh` to download Stockfish's two neural networks into `Engine/Networks/`.
2. Open `DuoChess.xcodeproj` in Xcode 27.2 or later (the project keeps its original name).
3. Choose the `DuoChessLab` scheme and an iPhone or iPhone Duo running iOS 26 or later.
4. For a real phone, choose your team under Signing & Capabilities, for the app and the widget.

## Layout

- `App/`: the SwiftUI app
- `Shared/`: types and data used by the app and its widgets
- `Widgets/`: Live Activity and the daily puzzle widget
- `Engine/Bridge/`: runs Stockfish inside the app process
- `Tools/`: the project generator, data tools and build helpers
- `docs/`: the privacy policy and support pages

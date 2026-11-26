import AVFoundation
import SwiftUI

/// The app's sounds: wooden clicks for moves, a soft bell for check, chords at the end of a game.
/// They play as ambient audio, so the ring/silent switch mutes them and music keeps playing.
@MainActor
final class Sounds {
    static let shared = Sounds()

    enum Effect: String, CaseIterable {
        case move, capture, castle, check, win, loss, draw, tick, correct, wrong, notify
    }

    private var players: [Effect: [AVAudioPlayer]] = [:]
    private var next: [Effect: Int] = [:]

    nonisolated static var enabled: Bool { UserDefaults.standard.object(forKey: "sound") as? Bool ?? true }
    nonisolated static var hapticsEnabled: Bool { UserDefaults.standard.object(forKey: "haptics") as? Bool ?? true }

    private init() {
        try? AVAudioSession.sharedInstance().setCategory(.ambient, options: [.mixWithOthers])
        for effect in Effect.allCases {
            guard let url = Bundle.main.url(forResource: effect.rawValue, withExtension: "wav") else { continue }
            // A few copies each, so quick moves don't cut a sound off.
            players[effect] = (0..<3).compactMap { _ in
                let p = try? AVAudioPlayer(contentsOf: url)
                p?.prepareToPlay()
                return p
            }
        }
    }

    func play(_ effect: Effect) {
        guard Self.enabled, !Snapshots.active, let list = players[effect], !list.isEmpty else { return }
        let i = next[effect, default: 0]
        next[effect] = (i + 1) % list.count
        let p = list[i]
        p.currentTime = 0
        p.play()
    }

    /// The right sound for a move from its notation.
    func play(san: String) {
        if san.hasSuffix("#") { return }          // the end-of-game sound follows
        if san.contains("+") { play(.check) }
        else if san.hasPrefix("O-O") { play(.castle) }
        else if san.contains("x") { play(.capture) }
        else { play(.move) }
    }
}

/// A haptic for a move: heavier for captures, sharper for check. Off when haptics are turned off.
func moveHaptic(_ san: String?) -> SensoryFeedback? {
    guard Sounds.hapticsEnabled, let san else { return nil }
    if san.contains("+") || san.contains("#") { return .impact(flexibility: .rigid, intensity: 0.9) }
    if san.contains("x") { return .impact(weight: .medium, intensity: 0.85) }
    return .impact(weight: .light, intensity: 0.7)
}

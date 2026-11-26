import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

/// Explains engine findings in plain English with Apple's on-device model. It is given only facts
/// Stockfish produced and is told never to add its own evaluation. Without the model, a sentence
/// built from the same facts is shown instead.
@MainActor
final class Coach {
    static let shared = Coach()
    private var cache: [String: String] = [:]

    struct Facts {
        let mover: String          // "White" or "Black"
        let move: String           // SAN, such as "Nf6"
        let grade: String          // "Blunder"
        let winBefore: Int         // mover's winning chances before, in percent
        let winAfter: Int          // and after
        let best: String?          // Stockfish's preferred move, if different
        let evalAfter: String      // "+1.3" or "M2", from White's side
        let fen: String            // position after the move

        var key: String { "\(fen)|\(move)|\(grade)" }

        /// A plain sentence that needs no model.
        var plain: String {
            let phrase: String
            switch grade {
            case "Book": phrase = "a book move"
            case "Best": phrase = "the best move"
            case "Inaccuracy": phrase = "an inaccuracy"
            case "Mistake": phrase = "a mistake"
            case "Blunder": phrase = "a blunder"
            default: phrase = grade.lowercased()
            }
            var s = "\(mover)'s \(move) is \(phrase)."
            if winBefore != winAfter {
                s += " \(mover)'s winning chances went from \(winBefore)% to \(winAfter)%."
            }
            if let best, best != move { s += " Stockfish preferred \(best)." }
            return s
        }
    }

    var modelAvailable: Bool {
        #if canImport(FoundationModels)
        if case .available = SystemLanguageModel.default.availability { return true }
        #endif
        return false
    }

    /// One or two sentences on why the move earned its rating, or nil if the model isn't available.
    func explain(_ facts: Facts) async -> String? {
        if let cached = cache[facts.key] { return cached }
        #if canImport(FoundationModels)
        guard modelAvailable else { return nil }
        let instructions = """
        You are a friendly chess coach. Explain chess moves in plain English for a club player, in at most two short sentences.
        Use only the facts you are given. Never state an evaluation, score or winning chance that is not in the facts.
        Do not invent moves other than those named. Do not use chess notation other than the moves named.
        """
        let prompt = """
        Position after the move (FEN): \(facts.fen)
        Move played by \(facts.mover): \(facts.move)
        Stockfish's rating of the move: \(facts.grade)
        \(facts.mover)'s winning chances before the move: \(facts.winBefore)%, after: \(facts.winAfter)%
        Engine evaluation after the move, from White's side: \(facts.evalAfter)
        \(facts.best.map { "Stockfish's preferred move instead: \($0)" } ?? "This was Stockfish's own choice.")
        Explain briefly what this move does and, if it was a mistake, what it allowed or what the preferred move would have achieved.
        """
        do {
            let session = LanguageModelSession(instructions: instructions)
            let response = try await session.respond(to: prompt)
            let text = response.content.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { return nil }
            cache[facts.key] = text
            return text
        } catch {
            return nil
        }
        #else
        return nil
        #endif
    }
}

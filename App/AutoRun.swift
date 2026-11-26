import Foundation

/// Lets the build helper start a test without touching the screen.
/// Pass -autorun signature, -autorun profiles or -autorun soak at launch.
enum AutoRun {
    @MainActor
    static func start() async {
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: "-autorun"), index + 1 < arguments.count else { return }
        LabLog.shared.add("autorun", "starting \(arguments[index + 1])")
        switch arguments[index + 1] {
        case "signature": await EngineClient.shared.runSignature()
        case "profiles": await EngineClient.shared.runProfiles()
        case "soak": await EngineClient.shared.runSoak(minutes: 2)
        case "enginegame": await EngineSelfTest.run()
        case "analysis": await EngineSelfTest.analysis()
        case "review": await EngineSelfTest.review()
        case "puzzles": await EngineSelfTest.puzzles()
        case "themes": EngineSelfTest.themesPage()
        case "spectator": EngineSelfTest.spectator()
        case "watch": await EngineSelfTest.watch()
        default: LabLog.shared.add("autorun", "unknown test")
        }
        LabLog.shared.add("autorun", "finished")
    }
}

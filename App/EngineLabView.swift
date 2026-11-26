import SwiftUI

struct EngineLabView: View {
    private let engine = EngineClient.shared

    var body: some View {
        List {
            Section("Status") {
                Text(engine.progress)
                Text(engine.lastInfo)
                    .font(.caption2.monospaced())
                    .lineLimit(3)
            }
            Section("Run one at a time") {
                Button("Check engine signature") { Task { await engine.runSignature() } }
                Button("Measure speed and memory, about 1 minute") { Task { await engine.runProfiles() } }
                Button("Heat test, 10 minutes") { Task { await engine.runSoak() } }
            }
            .disabled(engine.isRunning)
            Section {
                Text("Keep this screen open during a test. Results go to the report.")
            }
        }
        .navigationTitle("Stockfish")
    }
}

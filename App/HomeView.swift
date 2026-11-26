import SwiftUI

@available(iOS 27.1, *)
struct HomeView: View {
    private let log = LabLog.shared
    @State private var hingeText = "Waiting for hinge data"

    var body: some View {
        NavigationStack {
            List {
                Section("Device") {
                    Text(hingeText)
                }
                Section("Tests") {
                    NavigationLink("Hinge logger") { HingeLabView() }
                    NavigationLink("Touch and tent pose") { LimitsLabView() }
                    NavigationLink("Stockfish") { EngineLabView() }
                    NavigationLink("Spectator display and Camera Control") { CameraLabView() }
                    NavigationLink("Live Activity clock") { ClockLabView() }
                }
                Section("Report") {
                    ShareLink("Share report", item: log.fileURL)
                    Button("Clear report", role: .destructive) { log.clear() }
                    ForEach(Array(log.lines.suffix(30).reversed().enumerated()), id: \.offset) { _, line in
                        Text(line)
                            .font(.caption2.monospaced())
                    }
                }
            }
            .navigationTitle("DuoChess Lab")
        }
        .onHingeChange { _, context in
            if let hinge = context.hinge {
                hingeText = "Hinge found: \(Int(hinge.angle.degrees))° \(String(describing: hinge.status))"
            } else {
                hingeText = "No hinge on this device"
            }
        }
    }
}

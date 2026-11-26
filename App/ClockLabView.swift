import ActivityKit
import SwiftUI

/// Answers: can a Live Activity show a chess clock that keeps up with the game?
struct ClockLabView: View {
    @State private var activity: Activity<DuoClockAttributes>?
    @State private var side = "White"
    @State private var move = 1
    @State private var clockEnd = Date().addingTimeInterval(600)
    @State private var message = ""

    var body: some View {
        List {
            Section("In-app clock") {
                Text(timerInterval: Date()...clockEnd, countsDown: true)
                    .font(.largeTitle.monospacedDigit())
                Text("\(side) to move, move \(move)")
                Text(message)
            }
            Section("Controls") {
                Button("Start clock") { startClock() }
                    .disabled(activity != nil)
                Button("Switch side") { switchSide() }
                    .disabled(activity == nil)
                Button("End clock", role: .destructive) { endClock() }
                    .disabled(activity == nil)
            }
            Section("Compare the Dynamic Island with this screen") {
                Button("Always matched") { LabLog.shared.add("clock", "Live Activity matched the app") }
                Button("Lagged or drifted") { LabLog.shared.add("clock", "Live Activity lagged or drifted") }
            }
        }
        .navigationTitle("Live Activity clock")
    }

    private func state() -> DuoClockAttributes.ContentState {
        .init(activeSide: side, moveNumber: move, clockStart: Date(), clockEnd: clockEnd)
    }

    private func startClock() {
        clockEnd = Date().addingTimeInterval(600)
        do {
            activity = try Activity.request(
                attributes: DuoClockAttributes(gameName: "Lab game"),
                content: .init(state: state(), staleDate: clockEnd))
            message = "Live Activity started"
            LabLog.shared.add("clock", "Live Activity started")
        } catch {
            message = "Could not start: \(error.localizedDescription)"
            LabLog.shared.add("clock", message)
        }
    }

    private func switchSide() {
        side = side == "White" ? "Black" : "White"
        move += 1
        clockEnd = Date().addingTimeInterval(600)
        let content = ActivityContent(state: state(), staleDate: clockEnd)
        Task { await activity?.update(content) }
    }

    private func endClock() {
        let running = activity
        activity = nil
        message = "Ended"
        Task { await running?.end(nil, dismissalPolicy: .immediate) }
    }
}

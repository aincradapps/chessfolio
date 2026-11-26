import SwiftUI

/// Answers: does the app stay on the inner display in tent pose?
/// Touching both displays at once is tested in the spectator display test.
@available(iOS 27.1, *)
struct LimitsLabView: View {
    @Environment(\.horizontalSizeClass) private var horizontal
    @Environment(\.verticalSizeClass) private var vertical
    @State private var status = "unknown"
    @State private var taps = 0

    var body: some View {
        GeometryReader { proxy in
            List {
                Section("Now") {
                    Text("Hinge: \(status)")
                    Text("Size classes: \(String(describing: horizontal)) / \(String(describing: vertical))")
                    Text("Window: \(Int(proxy.size.width)) × \(Int(proxy.size.height)) pt")
                    Button("Tap counter: \(taps)") { taps += 1 }
                }
                Section("Tent pose") {
                    Text("Open this screen on the inner display, then fold the phone into a tent. Say what happens.")
                    Button("App stayed on the inner display") { record("stayed on inner", proxy.size) }
                    Button("App moved to the outer display") { record("moved to outer", proxy.size) }
                    Button("Inner display turned off") { record("inner turned off", proxy.size) }
                }
            }
        }
        .navigationTitle("Touch and tent pose")
        .onHingeChange { _, context in
            status = context.hinge.map { "\(Int($0.angle.degrees))° \(String(describing: $0.status))" } ?? "no hinge"
        }
    }

    private func record(_ result: String, _ size: CGSize) {
        LabLog.shared.add(
            "limits",
            "tent pose: \(result), hinge \(status), window \(Int(size.width))x\(Int(size.height)), taps \(taps)")
    }
}

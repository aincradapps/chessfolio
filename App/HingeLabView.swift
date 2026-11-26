import SwiftUI

/// Answers: is the angle smooth enough to drive the unfold, and where does the fold sit?
@available(iOS 27.1, *)
struct HingeLabView: View {
    private struct Sample {
        let time: TimeInterval
        let degrees: Double
        let status: String
    }

    @State private var samples: [Sample] = []
    @State private var recording = false
    @State private var angle = 0.0
    @State private var status = "unknown"

    var body: some View {
        GeometryReader { proxy in
            let divisions = proxy.reservedRegions(kind: .division)
            let occlusions = proxy.reservedRegions(kind: .occlusion)
            ZStack(alignment: .topLeading) {
                testBoard(in: proxy.size)
                ForEach(Array(divisions.enumerated()), id: \.offset) { _, region in
                    Rectangle()
                        .fill(.red.opacity(0.45))
                        .frame(width: max(region.frame.width, 2), height: region.frame.height)
                        .offset(x: region.frame.minX, y: region.frame.minY)
                }
                ForEach(Array(occlusions.enumerated()), id: \.offset) { _, region in
                    Rectangle()
                        .stroke(.orange, lineWidth: 2)
                        .frame(width: region.frame.width, height: region.frame.height)
                        .offset(x: region.frame.minX, y: region.frame.minY)
                }
                VStack(alignment: .leading, spacing: 8) {
                    Text("\(angle, specifier: "%.1f")°  \(status)")
                        .font(.title.monospacedDigit())
                    Text("Size \(Int(proxy.size.width)) × \(Int(proxy.size.height)) pt")
                    Text("Fold regions \(divisions.count), camera regions \(occlusions.count)")
                    Text("Samples \(samples.count)")
                    Button(recording ? "Stop and save" : "Start recording") { toggle() }
                        .buttonStyle(.borderedProminent)
                }
                .padding()
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
                .padding()
            }
        }
        .navigationTitle("Hinge")
        .onHingeChange { _, context in
            guard let hinge = context.hinge else {
                status = "no hinge"
                return
            }
            angle = hinge.angle.degrees
            status = String(describing: hinge.status)
            if recording {
                samples.append(Sample(time: Date().timeIntervalSinceReferenceDate, degrees: angle, status: status))
            }
        }
    }

    private func testBoard(in size: CGSize) -> some View {
        let side = min(size.width, size.height)
        let square = side / 8
        return ZStack(alignment: .topLeading) {
            ForEach(0..<64, id: \.self) { index in
                Rectangle()
                    .fill((index % 8 + index / 8).isMultiple(of: 2) ? Color(white: 0.85) : Color(white: 0.45))
                    .frame(width: square, height: square)
                    .offset(x: CGFloat(index % 8) * square, y: CGFloat(index / 8) * square)
            }
        }
        .frame(width: side, height: side, alignment: .topLeading)
        .position(x: size.width / 2, y: size.height / 2)
    }

    private func toggle() {
        if recording {
            recording = false
            summarize()
        } else {
            samples.removeAll()
            recording = true
        }
    }

    private func summarize() {
        guard samples.count > 1, let first = samples.first, let last = samples.last else {
            LabLog.shared.add("hinge", "Too few samples: \(samples.count)")
            return
        }
        let gaps = zip(samples.dropFirst(), samples).map { $0.time - $1.time }
        let reversals = zip(zip(samples, samples.dropFirst()), samples.dropFirst(2)).filter { pair, next in
            (pair.1.degrees - pair.0.degrees) * (next.degrees - pair.1.degrees) < 0
        }.count
        let duration = last.time - first.time
        let rate = duration > 0 ? Double(samples.count) / duration : 0
        let peakGap = (gaps.max() ?? 0) * 1000
        let summary = String(
            format: "samples %d, %.1f s, %.0f updates/s, largest gap %.0f ms, direction changes %d",
            samples.count, duration, rate, peakGap, reversals)
        LabLog.shared.add("hinge", summary)

        let rows = samples.map { "\($0.time),\($0.degrees),\($0.status)" }.joined(separator: "\n")
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        try? ("time,degrees,status\n" + rows).write(
            to: documents.appendingPathComponent("hinge-\(Int(first.time)).csv"),
            atomically: true, encoding: .utf8)
    }
}

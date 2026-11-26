import Foundation
import Observation
import UIKit

/// Talks UCI to the in-process engine and measures how it behaves on the device.
@MainActor
@Observable
final class EngineClient {
    static let shared = EngineClient()

    private(set) var isRunning = false
    private(set) var progress = "Idle"
    private(set) var lastInfo = ""

    private var waiting: [(prefix: String, continuation: CheckedContinuation<String, Never>)] = []
    private var lastNPS = 0
    private var lastDepth = 0
    private var started = false

    /// Lets the game engine hear the same output the Lab tests read.
    var listener: ((String) -> Void)?

    func start() {
        guard !started, let path = Bundle.main.resourcePath else { return }
        started = true
        sf_start(path, { line, _ in
            guard let line else { return }
            let text = String(cString: line)
            DispatchQueue.main.async {
                MainActor.assumeIsolated { EngineClient.shared.handle(text) }
            }
        }, nil)
    }

    private func handle(_ line: String) {
        listener?(line)
        if line.hasPrefix("info "), line.contains(" nps ") {
            lastInfo = line
            let words = line.split(separator: " ")
            if let i = words.firstIndex(of: "nps"), i + 1 < words.count { lastNPS = Int(words[i + 1]) ?? lastNPS }
            if let i = words.firstIndex(of: "depth"), i + 1 < words.count { lastDepth = Int(words[i + 1]) ?? lastDepth }
        }
        if line.contains("ERROR") || line.contains("rror:") {
            LabLog.shared.add("engine", line)
        }
        if let index = waiting.firstIndex(where: { line.hasPrefix($0.prefix) }) {
            waiting.remove(at: index).continuation.resume(returning: line)
        }
    }

    private func send(_ command: String) { sf_send(command) }

    private func wait(for prefix: String) async -> String {
        await withCheckedContinuation { waiting.append((prefix, $0)) }
    }

    private func configure(hash: Int, threads: Int) async {
        send("setoption name UCI_LimitStrength value false")
        send("setoption name Threads value \(threads)")
        send("setoption name Hash value \(hash)")
        send("isready")
        _ = await wait(for: "readyok")
    }

    /// Stockfish's own check. The node count must match its release number exactly.
    func runSignature() async {
        guard begin("Checking engine signature") else { return }
        send("uci")
        _ = await wait(for: "uciok")
        await configure(hash: 16, threads: 1)
        let started = Date()
        send("bench")
        let nodes = await wait(for: "Nodes searched")
        let count = nodes.split(separator: ":").last.map { $0.trimmingCharacters(in: .whitespaces) } ?? "?"
        let passed = count == "2050811"
        LabLog.shared.add(
            "engine",
            "signature \(passed ? "PASS" : "FAIL"): \(count), expected 2050811, took \(Int(Date().timeIntervalSince(started))) s")
        finish()
    }

    /// Measures speed and memory for each planned setting.
    func runProfiles() async {
        guard begin("Measuring settings") else { return }
        send("uci")
        _ = await wait(for: "uciok")
        for (hash, threads) in [(256, 2), (256, 4), (1024, 4)] {
            progress = "\(hash) MB, \(threads) threads"
            await configure(hash: hash, threads: threads)
            await search(seconds: 15, label: "\(hash) MB, \(threads) threads")
        }
        finish()
    }

    /// Ten minutes of full-strength search, as the spec's heat test.
    func runSoak(minutes: Int = 10) async {
        guard begin("Running \(minutes)-minute test") else { return }
        send("uci")
        _ = await wait(for: "uciok")
        await configure(hash: 1024, threads: 4)
        for minute in 1...minutes {
            progress = "Minute \(minute) of \(minutes)"
            await search(seconds: 60, label: "soak minute \(minute)")
        }
        finish()
    }

    private func search(seconds: Int, label: String) async {
        lastNPS = 0
        lastDepth = 0
        send("ucinewgame")
        send("position fen r3k2r/p1ppqpb1/bn2pnp1/3PN3/1p2P3/2N2Q1p/PPPBBPPP/R3K2R w KQkq - 0 1")
        send("go movetime \(seconds * 1000)")
        let move = await wait(for: "bestmove")
        LabLog.shared.add(
            "engine",
            "\(label): \(lastNPS / 1000) knps, depth \(lastDepth), \(move), memory \(Self.memoryMB()) MB, thermal \(Self.thermal())")
    }

    private func begin(_ title: String) -> Bool {
        guard !isRunning else { return false }
        isRunning = true
        progress = title
        start()
        return true
    }

    private func finish() {
        isRunning = false
        progress = "Finished"
    }

    private static func thermal() -> String {
        switch ProcessInfo.processInfo.thermalState {
        case .nominal: "nominal"
        case .fair: "fair"
        case .serious: "serious"
        case .critical: "critical"
        @unknown default: "unknown"
        }
    }

    private static func memoryMB() -> Int {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        return result == KERN_SUCCESS ? Int(info.phys_footprint / 1_048_576) : -1
    }
}

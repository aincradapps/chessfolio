@preconcurrency import AVFoundation
import AVKit
import SwiftUI

// MARK: Saved match videos

/// The match videos filmed for one game, with where each move and marked moment falls in them.
struct MatchRecording: Codable {
    struct Moment: Codable, Hashable {
        var seconds: Double
        var ply: Int
    }

    struct Segment: Codable {
        var file: String
        var started: Date
        var duration: Double
        /// Seconds into the video at which each ply (number of moves played) was reached.
        var plyTimes: [Int: Double]
        var moments: [Moment]
    }

    var segments: [Segment] = []

    var moments: [(segment: Int, moment: Moment)] {
        segments.enumerated().flatMap { i, s in s.moments.map { (i, $0) } }
    }

    /// The video and time to show a given move: the latest moment at or before it.
    func time(forPly ply: Int) -> (segment: Int, seconds: Double)? {
        var best: (Int, Double, Int)?
        for (i, s) in segments.enumerated() {
            for (p, t) in s.plyTimes where p <= ply {
                if best == nil || p > best!.2 || (p == best!.2 && i > best!.0) { best = (i, t, p) }
            }
        }
        if let best { return (best.0, best.1) }
        return segments.isEmpty ? nil : (0, 0)
    }
}

enum RecordingStore {
    static var folder: URL {
        let url = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("recordings")
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private static func index(_ id: UUID) -> URL { folder.appendingPathComponent("\(id.uuidString).json") }

    static func url(_ file: String) -> URL { folder.appendingPathComponent(file) }

    static func load(_ id: UUID) -> MatchRecording? {
        guard let data = try? Data(contentsOf: index(id)) else { return nil }
        return try? JSONDecoder().decode(MatchRecording.self, from: data)
    }

    static func has(_ id: UUID) -> Bool { FileManager.default.fileExists(atPath: index(id).path) }

    static func append(_ segment: MatchRecording.Segment, to id: UUID) {
        var rec = load(id) ?? MatchRecording()
        rec.segments.append(segment)
        if let data = try? JSONEncoder().encode(rec) { try? data.write(to: index(id), options: .atomic) }
    }

    static func delete(_ id: UUID) {
        if let rec = load(id) { for s in rec.segments { try? FileManager.default.removeItem(at: url(s.file)) } }
        try? FileManager.default.removeItem(at: index(id))
    }
}

// MARK: Recording

/// Films the game while Spectator Mode is on. The running camera is also what lets the outer
/// display show the live board to a viewer.
@MainActor
@Observable
final class SpectatorRecorder {
    enum Lens: String { case front, back }

    private(set) var recording = false
    private(set) var starting = false
    private(set) var startedAt: Date?
    private(set) var outerAvailable = false
    private(set) var problem: String?
    private(set) var momentCount = 0
    var lens: Lens = .front
    /// False shows the board to a viewer without saving any video: the camera still has to run,
    /// because that is what lets iPhone Duo use the outer display, but its frames are thrown away.
    private(set) var keepsVideo = true

    @ObservationIgnored let session = AVCaptureSession()
    @ObservationIgnored private let output = AVCaptureMovieFileOutput()
    /// Board-only mode: frames go here and are dropped at once. A session needs an output for the
    /// camera to actually run, and only a running camera opens the outer display.
    @ObservationIgnored private let frames = AVCaptureVideoDataOutput()
    @ObservationIgnored private let dropper = FrameDropper()
    @ObservationIgnored private let queue = DispatchQueue(label: "duochess.spectator")
    @ObservationIgnored private let finisher = Finisher()
    @ObservationIgnored private var gameID: UUID?
    @ObservationIgnored private var segment: MatchRecording.Segment?

    func setOuterAvailable(_ available: Bool) { outerAvailable = available }

    var elapsed: TimeInterval { startedAt.map { Date().timeIntervalSince($0) } ?? 0 }

    func start(gameID: UUID, ply: Int, keepVideo: Bool = true) async {
        guard !recording, !starting else { return }
        starting = true
        problem = nil
        defer { starting = false }
        guard await AVCaptureDevice.requestAccess(for: .video) else {
            problem = "Camera access is off. Turn it on in Settings › ChessFolio."
            return
        }
        keepsVideo = keepVideo
        let withSound = keepVideo ? await AVCaptureDevice.requestAccess(for: .audio) : false
        let position: AVCaptureDevice.Position = lens == .front ? .front : .back
        guard let camera = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: position)
                ?? AVCaptureDevice.default(for: .video),
              let videoIn = try? AVCaptureDeviceInput(device: camera) else {
            problem = "No camera is available."
            return
        }
        session.beginConfiguration()
        for input in session.inputs { session.removeInput(input) }
        session.sessionPreset = keepVideo ? .high : .low
        if session.canAddInput(videoIn) { session.addInput(videoIn) }
        if withSound, let mic = AVCaptureDevice.default(for: .audio), let micIn = try? AVCaptureDeviceInput(device: mic),
           session.canAddInput(micIn) {
            session.addInput(micIn)
        }
        for o in session.outputs { session.removeOutput(o) }
        if keepVideo {
            if session.canAddOutput(output) { session.addOutput(output) }
        } else {
            frames.alwaysDiscardsLateVideoFrames = true
            frames.setSampleBufferDelegate(dropper, queue: queue)
            if session.canAddOutput(frames) { session.addOutput(frames) }
        }
        session.commitConfiguration()

        let running = session
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            queue.async { running.startRunning(); done.resume() }
        }
        self.gameID = gameID
        startedAt = Date()
        if keepVideo {
            let file = "\(gameID.uuidString)-\(Int(Date().timeIntervalSince1970)).mov"
            output.startRecording(to: RecordingStore.url(file), recordingDelegate: finisher)
            segment = .init(file: file, started: Date(), duration: 0, plyTimes: [ply: 0], moments: [])
        } else {
            segment = nil
        }
        momentCount = 0
        recording = true
    }

    /// Notes where in the video the game reached this many moves.
    func noteMove(ply: Int) {
        guard recording else { return }
        segment?.plyTimes[ply] = elapsed
    }

    /// A Camera Control press: mark this moment to find it again in review.
    func markMoment(ply: Int) {
        guard recording, keepsVideo else { return }
        segment?.moments.append(.init(seconds: max(0, elapsed - 2), ply: ply))
        momentCount += 1
    }

    func stop() {
        guard recording else { return }
        recording = false
        if keepsVideo { output.stopRecording() }
        let running = session
        queue.async { running.stopRunning() }
        if var segment, let gameID {
            segment.duration = elapsed
            RecordingStore.append(segment, to: gameID)
        }
        segment = nil
        startedAt = nil
    }

    private final class FrameDropper: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate {
        func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {}
    }

    private final class Finisher: NSObject, AVCaptureFileOutputRecordingDelegate {
        func fileOutput(_ output: AVCaptureFileOutput, didFinishRecordingTo outputFileURL: URL,
                        from connections: [AVCaptureConnection], error: Error?) {}
    }
}

// MARK: Outer display

/// What the viewer sees on the outer display: the live board, both clocks and the last move.
struct SpectatorView: View {
    let model: GameModel
    let theme: DuoTheme
    let recorder: SpectatorRecorder

    private static let base: CGFloat = 512

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let wide = size.width > size.height
            let side = wide ? min(size.height - 40, size.width * 0.58) : min(size.width - 32, size.height - 230)
            ZStack {
                ThemeBackground(theme: theme)
                if wide {
                    HStack(spacing: 20) {
                        board(side)
                        VStack(alignment: .leading, spacing: 14) {
                            header
                            player(white: !model.flipped ? false : true)
                            player(white: !model.flipped ? true : false)
                            lastMove
                        }
                    }
                    .padding(20)
                } else {
                    VStack(spacing: 12) {
                        header
                        player(white: model.flipped)
                        board(side)
                        player(white: !model.flipped)
                        lastMove
                    }
                    .padding(16)
                }
            }
        }
        .preferredColorScheme(theme.colorScheme)
    }

    private func board(_ side: CGFloat) -> some View {
        let s = max(64, (side / 1.11 / 8).rounded(.down) * 8)
        let scale = s / Self.base
        let outer = (Self.base + 2 * BoardView.frameWidth(for: Self.base)) * scale
        return BoardView(model: model, theme: theme, size: Self.base, interactive: false)
            .scaleEffect(scale)
            .frame(width: outer, height: outer)
    }

    private var header: some View {
        HStack(spacing: 8) {
            if recorder.keepsVideo {
                TimelineView(.periodic(from: .now, by: 1)) { _ in
                    HStack(spacing: 6) {
                        Circle().fill(Color(hex: 0xE5484D)).frame(width: 8, height: 8)
                        Text(verbatim: Self.duration(recorder.elapsed))
                            .font(.system(size: 12, weight: .semibold).monospacedDigit())
                            .foregroundStyle(theme.text)
                    }
                }
            }
            Text("LIVE").font(DuoFont.label(10)).tracking(2).foregroundStyle(theme.muted)
            Spacer()
            DuoWordmark(theme: theme, size: 18)
        }
    }

    private func player(white: Bool) -> some View {
        let active = model.outcome == nil && model.position.whiteToMove == white
        return HStack(spacing: 10) {
            PieceIcon(theme: theme, piece: Piece(kind: .king, white: white), height: 22)
            Text(model.name(white: white)).font(DuoFont.serif(18)).foregroundStyle(theme.text).lineLimit(1)
            Spacer()
            Text(verbatim: model.timeText(white: white))
                .font(DuoFont.clock(24, weight: active ? .regular : .light))
                .foregroundStyle(active ? AnyShapeStyle(theme.metalGradient) : AnyShapeStyle(theme.muted))
        }
        .padding(.horizontal, 14)
        .frame(height: 46)
        .glass(theme, radius: 16, active: active)
    }

    @ViewBuilder private var lastMove: some View {
        if let outcome = model.outcome {
            Text(model.resultTitle + " · " + outcome.reason)
                .font(DuoFont.serif(17, italic: true)).foregroundStyle(theme.metal)
        } else if let san = model.sans.last {
            let ply = model.sans.count
            HStack(spacing: 6) {
                Text(verbatim: "\((ply + 1) / 2)\(ply % 2 == 1 ? "." : "…")").font(DuoFont.serif(15, italic: true)).foregroundStyle(theme.faint)
                MoveCell(theme: theme, san: san, white: ply % 2 == 1, size: 15)
            }
        }
    }

    static func duration(_ t: TimeInterval) -> String {
        let s = Int(t)
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
    }
}

// MARK: Watching

/// The match video for a game, starting at the move shown in review, with the marked moments.
struct MatchVideoView: View {
    let theme: DuoTheme
    let record: GameRecord
    let startPly: Int
    @Environment(\.dismiss) private var dismiss
    @State private var player = AVPlayer()
    @State private var segment = 0
    private let recording: MatchRecording

    init(theme: DuoTheme, record: GameRecord, startPly: Int) {
        self.theme = theme
        self.record = record
        self.startPly = startPly
        recording = RecordingStore.load(record.id) ?? MatchRecording()
    }

    var body: some View {
        ZStack {
            ThemeBackground(theme: theme)
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("MATCH VIDEO").font(DuoFont.label()).tracking(2.4).foregroundStyle(theme.muted)
                        Text("\(record.whiteName)  v  \(record.blackName)").font(DuoFont.serif(24)).foregroundStyle(theme.text).lineLimit(1)
                    }
                    Spacer()
                    if recording.segments.indices.contains(segment) {
                        ShareLink(item: RecordingStore.url(recording.segments[segment].file)) {
                            Image(systemName: "square.and.arrow.up")
                                .font(.system(size: 15, weight: .medium)).foregroundStyle(theme.metal)
                                .frame(width: 36, height: 36).glass(theme, radius: 18)
                        }
                    }
                    Button { dismiss() } label: {
                        Image(systemName: "xmark").font(.system(size: 14, weight: .semibold)).foregroundStyle(theme.text)
                            .frame(width: 36, height: 36).glass(theme, radius: 18)
                    }
                    .buttonStyle(.plain)
                }
                VideoPlayer(player: player)
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .frame(maxHeight: .infinity)
                if !recording.moments.isEmpty || recording.segments.count > 1 {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            if recording.segments.count > 1 {
                                ForEach(recording.segments.indices, id: \.self) { i in
                                    chip("Part \(i + 1)", symbol: "film", selected: i == segment) { play(i, at: 0) }
                                }
                            }
                            ForEach(Array(recording.moments.enumerated()), id: \.offset) { n, item in
                                chip("Moment \(n + 1) · move \(max(1, (item.moment.ply + 1) / 2))", symbol: "camera.shutter.button") {
                                    play(item.segment, at: item.moment.seconds)
                                }
                            }
                        }
                    }
                }
            }
            .padding(22)
        }
        .preferredColorScheme(theme.colorScheme)
        .onAppear {
            let start = recording.time(forPly: startPly) ?? (0, 0)
            play(start.segment, at: start.seconds)
        }
        .onDisappear { player.pause() }
    }

    private func play(_ i: Int, at seconds: Double) {
        guard recording.segments.indices.contains(i) else { return }
        if i != segment || player.currentItem == nil {
            player.replaceCurrentItem(with: AVPlayerItem(url: RecordingStore.url(recording.segments[i].file)))
            segment = i
        }
        player.seek(to: CMTime(seconds: seconds, preferredTimescale: 600))
        player.play()
    }

    private func chip(_ title: String, symbol: String, selected: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(selected ? theme.onMetal : theme.text)
                .padding(.horizontal, 12).frame(height: 32)
                .background { if selected { Capsule().fill(theme.metalGradient) } else { Capsule().fill(theme.panel) } }
        }
        .buttonStyle(.plain)
    }
}

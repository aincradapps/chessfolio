@preconcurrency import AVFoundation
import AVKit
import SwiftUI

/// Answers: does the outer display show a live board while recording, can it
/// take touch, and does a Camera Control press reach the app?
@available(iOS 27.1, *)
struct CameraLabView: View {
    @State private var camera = CameraSession()
    @State private var accessoryEnabled = true
    @State private var accessoryAvailable = false
    @State private var outerTaps = 0
    @State private var innerTaps = 0
    @State private var controlPresses = 0

    var body: some View {
        GeometryReader { proxy in
            let occlusions = proxy.reservedRegions(kind: .occlusion)
            ZStack {
                CameraPreview(session: camera.session)
                    .ignoresSafeArea()
                VStack(spacing: 12) {
                    Spacer()
                    VStack(alignment: .leading, spacing: 6) {
                        Text(camera.status)
                        Text("Spectator display available: \(accessoryAvailable ? "yes" : "no")")
                        Text("Outer taps \(outerTaps), inner taps \(innerTaps)")
                        Text("Camera Control presses \(controlPresses)")
                        Text("Camera regions on this screen: \(occlusions.count)")
                        Button("Inner tap target") { innerTaps += 1 }
                            .buttonStyle(.bordered)
                        Button("Save results") { save(occlusions: occlusions.count) }
                            .buttonStyle(.borderedProminent)
                    }
                    .padding()
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
                }
                .padding()
            }
        }
        .navigationTitle("Spectator display")
        .sceneAccessory {
            CameraCaptureAccessory(isEnabled: $accessoryEnabled) {
                SpectatorTestView(taps: $outerTaps)
            }
            .onAvailabilityChange { available in
                accessoryAvailable = available
                LabLog.shared.add("camera", "spectator display available: \(available)")
            }
        }
        .onCameraCaptureEvent { event in
            if event.phase == .ended {
                controlPresses += 1
                LabLog.shared.add("camera", "Camera Control press received")
            }
        }
        .task { await camera.start() }
        .onDisappear { camera.stop() }
    }

    private func save(occlusions: Int) {
        LabLog.shared.add(
            "camera",
            "\(camera.status); spectator available \(accessoryAvailable); outer taps \(outerTaps); inner taps \(innerTaps); control presses \(controlPresses); camera regions \(occlusions)")
    }
}

@available(iOS 27.1, *)
private struct SpectatorTestView: View {
    @Binding var taps: Int

    var body: some View {
        VStack(spacing: 16) {
            Text("Spectator board")
                .font(.title)
            Grid(horizontalSpacing: 0, verticalSpacing: 0) {
                ForEach(0..<8, id: \.self) { rank in
                    GridRow {
                        ForEach(0..<8, id: \.self) { file in
                            Rectangle()
                                .fill((rank + file).isMultiple(of: 2) ? Color(white: 0.85) : Color(white: 0.45))
                                .aspectRatio(1, contentMode: .fit)
                        }
                    }
                }
            }
            .frame(maxWidth: 240)
            Button("Tap test: \(taps)") { taps += 1 }
                .buttonStyle(.borderedProminent)
        }
        .padding()
    }
}

@available(iOS 27.1, *)
private struct CameraPreview: UIViewRepresentable {
    let session: AVCaptureSession

    final class PreviewView: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
    }

    func makeUIView(context: Context) -> PreviewView {
        let view = PreviewView()
        if let layer = view.layer as? AVCaptureVideoPreviewLayer {
            layer.session = session
            layer.videoGravity = .resizeAspectFill
        }
        return view
    }

    func updateUIView(_ uiView: PreviewView, context: Context) {}
}

@available(iOS 27.1, *)
@MainActor
@Observable
private final class CameraSession {
    let session = AVCaptureSession()
    private(set) var status = "Camera not started"
    private let queue = DispatchQueue(label: "duochess.camera")

    func start() async {
        guard await AVCaptureDevice.requestAccess(for: .video) else {
            status = "Camera permission denied"
            return
        }
        guard
            let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back)
                ?? AVCaptureDevice.default(for: .video),
            let input = try? AVCaptureDeviceInput(device: device)
        else {
            status = "No camera on this device"
            return
        }
        session.beginConfiguration()
        if session.canAddInput(input) { session.addInput(input) }
        session.commitConfiguration()
        let running = session
        queue.async { running.startRunning() }
        status = "Camera: \(device.localizedName)"
    }

    func stop() {
        let running = session
        queue.async { running.stopRunning() }
    }
}

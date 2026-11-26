import CoreMotion
import Observation

/// Tells a phone lying flat on a table from one held in the hand, using gravity.
/// No permission is needed for device motion.
@MainActor
@Observable
final class MotionWatcher {
    static let shared = MotionWatcher()

    private(set) var flat = false
    private let manager = CMMotionManager()
    private var users = 0

    func start() {
        users += 1
        guard users == 1, manager.isDeviceMotionAvailable else { return }
        manager.deviceMotionUpdateInterval = 0.25
        manager.startDeviceMotionUpdates(to: .main) { [weak self] motion, _ in
            guard let self, let g = motion?.gravity else { return }
            // Enter "flat" near level, leave it only after a clear tilt, so it doesn't flicker.
            let z = abs(g.z)
            if self.flat { if z < 0.82 { self.flat = false } } else if z > 0.94 { self.flat = true }
        }
    }

    func stop() {
        users = max(0, users - 1)
        if users == 0 { manager.stopDeviceMotionUpdates() }
    }
}

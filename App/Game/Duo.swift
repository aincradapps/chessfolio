import SwiftUI
import UIKit

/// iPhone Duo support in one place. The fold, the hinge angle and the outer display's spectator
/// screen exist only on iPhone Duo (iOS 27.1 and later); every other iPhone gets the one-screen app.
@MainActor
@Observable
final class DuoDevice {
    static let shared = DuoDevice()

    /// True on iPhone Duo: its screens match a Duo display, or the system reports a hinge.
    private(set) var isDuo: Bool

    private init() {
        let b = UIScreen.main.bounds.size
        let long = max(b.width, b.height), short = min(b.width, b.height)
        let duoSizes: [(CGFloat, CGFloat)] = [(678, 466), (890, 626)]
        let sizeMatch = duoSizes.contains { abs($0.0 - long) < 30 && abs($0.1 - short) < 30 }
        if #available(iOS 27.1, *) { isDuo = sizeMatch } else { isDuo = false }
    }

    func sawHinge(_ present: Bool) { if present { isDuo = true } }
}

extension View {
    /// Reports the hinge angle in degrees as the phone folds; nil when there is no hinge to report.
    @ViewBuilder func onHingeAngle(_ action: @escaping (Double?) -> Void) -> some View {
        if #available(iOS 27.1, *) {
            self.onHingeChange { _, context in
                let angle = context.hinge?.angle.degrees
                DuoDevice.shared.sawHinge(angle != nil)
                action(angle)
            }
        } else {
            self
        }
    }

    /// Spectator Mode's viewer screen on the outer display, and Camera Control presses while it runs.
    @ViewBuilder func spectatorScreen<V: View>(isEnabled: Binding<Bool>, onAvailability: @escaping (Bool) -> Void,
                                               onCameraPress: @escaping () -> Void,
                                               @ViewBuilder content: @escaping () -> V) -> some View {
        if #available(iOS 27.1, *) {
            self
                .sceneAccessory {
                    CameraCaptureAccessory(isEnabled: isEnabled) { content() }
                        .onAvailabilityChange { onAvailability($0) }
                }
                .onCameraCaptureEvent { event in if event.phase == .ended { onCameraPress() } }
        } else {
            self
        }
    }
}

extension GeometryProxy {
    /// Where the fold divides the display, when it does.
    var foldRegions: [CGRect] {
        if #available(iOS 27.1, *) { return reservedRegions(kind: .division).map(\.frame) }
        return []
    }
}

import CoreMotion
import Foundation
import OloKit

/// Pocket mode (10 December 2026): when Olo asks you something in Talk to Olo, nod for yes or shake
/// your head for no, with AirPods in, and the phone can stay in your pocket. Head motion comes from
/// the AirPods (AirPods Pro, AirPods Max, AirPods 3rd generation and later, some Beats); it is read
/// on this iPhone only while Olo waits for your answer, and never sent anywhere.
@MainActor
final class HeadNod {
    static let preferenceKey = "olo.answerWithNod"
    static var wanted: Bool { UserDefaults.standard.bool(forKey: preferenceKey) }

    private let manager = CMHeadphoneMotionManager()
    private var detector = HeadGestureDetector()
    private var handler: ((HeadGestureDetector.Gesture) -> Void)?

    var available: Bool { manager.isDeviceMotionAvailable }
    var running: Bool { manager.isDeviceMotionActive }

    /// Watches for one nod or shake; `found` is called once, then watching stops.
    func watch(_ found: @escaping (HeadGestureDetector.Gesture) -> Void) {
        stop()
        guard HeadNod.wanted, available else { return }
        detector.reset()
        handler = found
        manager.startDeviceMotionUpdates(to: .main) { [weak self] motion, _ in
            guard let motion else { return }
            let t = Date().timeIntervalSince1970
            let pitch = motion.attitude.pitch, yaw = motion.attitude.yaw
            Task { @MainActor [weak self] in self?.reading(t: t, pitch: pitch, yaw: yaw) }
        }
    }

    private func reading(t: TimeInterval, pitch: Double, yaw: Double) {
        guard handler != nil, let g = detector.push(t: t, pitch: pitch, yaw: yaw) else { return }
        let h = handler
        stop()
        h?(g)
    }

    func stop() {
        handler = nil
        if manager.isDeviceMotionActive { manager.stopDeviceMotionUpdates() }
    }
}

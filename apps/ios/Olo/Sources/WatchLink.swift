import Foundation
import OloKit
import WatchConnectivity

/// Sends My Day's share (MyDayShare: routine titles and times, medicine names and whether due or taken,
/// who to call) to Olo on the Apple Watch, and hears back when "Taken" is tapped there. Nothing else
/// goes to the watch, and nothing goes through Helius Network: this is Apple's own phone to watch link.
@MainActor
final class WatchLink: NSObject, WCSessionDelegate {
    static let shared = WatchLink()
    /// Set by CareStore at start: marks a medicine taken when the watch says so.
    var onTaken: ((UUID) -> Void)?
    private var pending: MyDayShare??

    func activate() {
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    func send(_ share: MyDayShare?) {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        guard session.activationState == .activated else { pending = .some(share); return }
        guard session.isPaired, session.isWatchAppInstalled else { return }
        let context: [String: Any] = share?.data().map { ["myday": $0] } ?? ["myday": Data()]
        try? session.updateApplicationContext(context)
    }

    nonisolated func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {
        Task { @MainActor in
            if let p = self.pending { self.pending = nil; self.send(p) }
        }
    }

    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}
    nonisolated func sessionDidDeactivate(_ session: WCSession) { WCSession.default.activate() }

    nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
        guard let id = (userInfo["taken"] as? String).flatMap(UUID.init(uuidString:)) else { return }
        Task { @MainActor in self.onTaken?(id) }
    }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        guard let id = (message["taken"] as? String).flatMap(UUID.init(uuidString:)) else { return }
        Task { @MainActor in self.onTaken?(id) }
    }
}

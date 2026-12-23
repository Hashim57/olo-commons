import SwiftUI
import WatchConnectivity
import WatchKit

// Olo on the Apple Watch (23 December 2026): My Day on the wrist for someone living with memory loss.
// What is happening now and next, the medicines due with a "Taken" button, Help that calls the carer,
// and the time told as taps for someone who cannot see the screen. The iPhone sends a small share
// (MyDayShare) over Apple's phone to watch link; nothing goes through Helius Network.

@main
struct OloWatchApp: App {
    @StateObject private var store = WatchStore()

    var body: some Scene {
        WindowGroup {
            WatchDayView().environmentObject(store)
        }
    }
}

@MainActor
final class WatchStore: NSObject, ObservableObject, WCSessionDelegate {
    @Published private(set) var share: MyDayShare?
    /// Medicines tapped "Taken" here, shown at once while the iPhone catches up.
    @Published private(set) var tapped: Set<String> = []
    private let saved = "olo.watch.myday"

    override init() {
        super.init()
        share = MyDayShare.from(UserDefaults.standard.data(forKey: saved))
        if WCSession.isSupported() {
            WCSession.default.delegate = self
            WCSession.default.activate()
        }
    }

    func taken(_ med: MyDayShare.Med) {
        tapped.insert(med.id)
        WKInterfaceDevice.current().play(.success)
        let message = ["taken": med.id]
        if WCSession.default.isReachable {
            WCSession.default.sendMessage(message, replyHandler: nil) { _ in WCSession.default.transferUserInfo(message) }
        } else {
            WCSession.default.transferUserInfo(message)
        }
    }

    private func take(_ context: [String: Any]) {
        guard let data = context["myday"] as? Data else { return }
        let s = MyDayShare.from(data)
        share = s
        tapped = []
        UserDefaults.standard.set(data, forKey: saved)
    }

    nonisolated func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {
        let context = session.receivedApplicationContext
        Task { @MainActor in self.take(context) }
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext context: [String: Any]) {
        Task { @MainActor in self.take(context) }
    }
}

struct WatchDayView: View {
    @EnvironmentObject var store: WatchStore
    @State private var tapping = false

    var body: some View {
        NavigationStack {
            TimelineView(.periodic(from: .now, by: 60)) { context in
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        header(context.date)
                        if let s = store.share {
                            routine(s, now: context.date)
                            medicines(s)
                            help(s)
                        } else {
                            Text("Open Olo on your iPhone and set up My Day.").font(.footnote).foregroundStyle(.secondary)
                        }
                        Button { Task { await tapTheTime() } } label: {
                            Label(tapping ? "Tapping the time" : "Tap the time", systemImage: "hand.tap.fill")
                        }
                        .disabled(tapping)
                        .accessibilityHint("Taps the hour on your wrist: a long tap for each hour, then a short tap for each quarter hour")
                    }
                }
            }
        }
    }

    private func header(_ now: Date) -> some View {
        HStack(spacing: 8) {
            OloFace(mood: .happy, size: 40, animated: false)
            VStack(alignment: .leading, spacing: 0) {
                Text(store.share.map { $0.name.isEmpty ? "Hello" : "Hello, \($0.name)" } ?? "Hello").font(.headline).lineLimit(1)
                Text(now, format: .dateTime.weekday(.wide).day().month()).font(.caption2).foregroundStyle(.secondary)
            }
        }
    }

    private func routine(_ s: MyDayShare, now: Date) -> some View {
        let pos = s.position(at: now)
        return VStack(alignment: .leading, spacing: 4) {
            if let n = pos.now {
                Text("NOW").font(.caption2.weight(.bold)).foregroundStyle(.secondary)
                Text(n.title).font(.title3.weight(.semibold))
            }
            if let n = pos.next {
                Text("NEXT AT \(n.shown)").font(.caption2.weight(.bold)).foregroundStyle(.secondary)
                Text(n.title).font(.body)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func medicines(_ s: MyDayShare) -> some View {
        ForEach(s.meds.filter { $0.dueNow && !$0.takenToday }) { med in
            let done = store.tapped.contains(med.id)
            VStack(alignment: .leading, spacing: 4) {
                Text(med.name).font(.headline)
                if let d = med.dose { Text(d).font(.caption2).foregroundStyle(.secondary) }
                Button { store.taken(med) } label: {
                    Label(done ? "Taken" : "I've taken it", systemImage: done ? "checkmark.circle.fill" : "hand.thumbsup.fill")
                }
                .tint(done ? .green : .orange)
                .disabled(done)
            }
        }
    }

    @ViewBuilder
    private func help(_ s: MyDayShare) -> some View {
        if let phone = s.helpPhone?.filter({ $0.isNumber || $0 == "+" }), !phone.isEmpty, let url = URL(string: "tel:\(phone)") {
            Button { WKApplication.shared().openSystemURL(url) } label: {
                Label("Help: call \(s.helpName ?? "")", systemImage: "phone.fill")
            }
            .tint(.red)
        }
    }

    /// One long tap per hour (1 to 12), a pause, then one short tap per quarter hour gone.
    private func tapTheTime() async {
        tapping = true
        defer { tapping = false }
        let c = Calendar.current.dateComponents([.hour, .minute], from: Date())
        let hour = (c.hour ?? 0) % 12 == 0 ? 12 : (c.hour ?? 0) % 12
        let quarters = (c.minute ?? 0) / 15
        let device = WKInterfaceDevice.current()
        for _ in 0..<hour {
            device.play(.directionUp)
            try? await Task.sleep(for: .milliseconds(650))
        }
        try? await Task.sleep(for: .milliseconds(900))
        for _ in 0..<quarters {
            device.play(.click)
            try? await Task.sleep(for: .milliseconds(400))
        }
    }
}

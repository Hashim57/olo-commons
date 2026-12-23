import CoreImage.CIFilterBuiltins
import OloKit
import SwiftUI
import UIKit
import UserNotifications

// The carer link on the iPhone (23 December 2026). Two sides:
// - The person's phone shares My Day (CarerShare): it seals the state of the day and a few events on the
//   phone and posts them to helius-olo.io, which relays boxes it cannot open (OloKit CarerLink.swift).
// - The carer's phone follows people (CarerFollow): it reads the boxes, opens them, and is woken by a
//   push that says only that there is news.
// The secrets are kept in the Keychain on this iPhone.

// MARK: - Sharing, on the person's phone

@MainActor
final class CarerShare: ObservableObject {
    static let shared = CarerShare()
    private static let account = "olo.carer.share"
    @Published private(set) var secret: CarerSecret?
    var api = OloAPI()
    private var lastState: Date?
    private var pendingState: CarerState?

    init() {
        if let raw = Keychain.read(Self.account), let data = raw.data(using: .utf8) {
            secret = try? JSONDecoder().decode(CarerSecret.self, from: data)
        }
    }

    func start() -> CarerSecret {
        if let secret { return secret }
        let s = CarerSecret.new()
        if let data = try? JSONEncoder().encode(s) { Keychain.write(Self.account, String(decoding: data, as: UTF8.self)) }
        secret = s
        return s
    }

    /// Stop sharing: the relay deletes everything under the link, and the secret goes from the Keychain.
    func stop() async {
        guard let s = secret else { return }
        try? await api.carerUnlink(s)
        Keychain.write(Self.account, nil)
        secret = nil
        UserDefaults.standard.removeObject(forKey: Self.sentKey)
    }

    /// The state of the day, at most once a minute (and at once when `now` is asked).
    func state(_ p: CareProfile, force: Bool = false) {
        guard let s = secret, p.isSetUp, !ScreenshotMode.on else { return }
        let st = CarerState.of(p, now: Date())
        if !force, let last = lastState, Date().timeIntervalSince(last) < 60 { pendingState = st; return }
        lastState = Date()
        pendingState = nil
        Task { if let box = try? CarerSeal.seal(st, key: s.key) { try? await api.carerPost(s, kind: "state", box: box) } }
    }

    func event(_ e: CarerEvent) {
        guard let s = secret, !ScreenshotMode.on else { return }
        Task { if let box = try? CarerSeal.seal(e, key: s.key) { try? await api.carerPost(s, kind: e.isAlert ? "alert" : "event", box: box) } }
    }

    private static let sentKey = "olo.carer.sent"

    /// Overdue doses and the evening summary, each sent once. Called when My Day is open or comes back.
    func check(_ p: CareProfile, now: Date = Date()) {
        guard secret != nil, p.isSetUp, !ScreenshotMode.on else { return }
        let today = CareGuide.dayKey(now)
        var sent = (UserDefaults.standard.stringArray(forKey: Self.sentKey) ?? []).filter { $0.hasPrefix(today) }
        for (key, e) in CarerEvent.overdue(p, now: now) where !sent.contains(key) {
            event(e)
            sent.append(key)
        }
        let summaryKey = "\(today).summary"
        if ClockTime.of(now).minutes >= 20 * 60 + 30, !sent.contains(summaryKey) {
            event(CarerEvent.summary(p, at: now))
            sent.append(summaryKey)
        }
        UserDefaults.standard.set(sent, forKey: Self.sentKey)
        if let pending = pendingState, let s = secret {
            pendingState = nil
            lastState = Date()
            Task { if let box = try? CarerSeal.seal(pending, key: s.key) { try? await api.carerPost(s, kind: "state", box: box) } }
        }
    }
}

/// The QR code of the invite, made on the phone.
enum InviteCode {
    static func image(_ text: String) -> UIImage? {
        let f = CIFilter.qrCodeGenerator()
        f.message = Data(text.utf8)
        f.correctionLevel = "M"
        guard let out = f.outputImage?.transformed(by: CGAffineTransform(scaleX: 10, y: 10)),
              let cg = CIContext().createCGImage(out, from: out.extent) else { return nil }
        return UIImage(cgImage: cg)
    }
}

/// In the carer settings: share with a carer, show the code again, or stop sharing.
struct ShareWithCarerView: View {
    @EnvironmentObject var guide: CareStore
    @ObservedObject private var share = CarerShare.shared
    @State private var confirmStop = false

    var body: some View {
        Form {
            if let s = share.secret {
                Section {
                    if let img = InviteCode.image(s.inviteURL.absoluteString) {
                        Image(uiImage: img).interpolation(.none).resizable().scaledToFit().frame(maxWidth: 240).frame(maxWidth: .infinity)
                            .accessibilityLabel("A code for the carer's phone camera")
                    }
                    ShareLink(item: s.inviteURL, message: Text("Follow \(guide.profile.callName)'s day with Olo. Open this link on your phone; keep it to yourself.")) {
                        Label("Send the link to a carer", systemImage: "square.and.arrow.up")
                    }
                } header: { Text("Sharing is on") } footer: {
                    Text("The carer scans this code with their phone's camera, or opens the link you send. They see it in the Olo app or at helius-olo.io/carer. Anyone with the link can see the updates, so send it only to people you trust.")
                }
                Section {
                    Button("Send an update now") { share.state(guide.profile, force: true) }
                    Button("Stop sharing", role: .destructive) { confirmStop = true }
                } footer: {
                    Text("Stop sharing deletes the link and everything sent under it. A new link can be made at any time.")
                }
            } else {
                Section {
                    Button { _ = share.start(); share.state(guide.profile, force: true) } label: {
                        Label("Share with a carer", systemImage: "person.2.badge.key").font(.headline)
                    }
                } footer: {
                    Text("With \(guide.profile.callName.isEmpty ? "the person" : guide.profile.callName)'s agreement. A carer sees, on their own phone: now and next in the routine, which medicines were taken and when, how many things were ticked, how many questions were asked and about what, and when Help or Take me home was pressed. They get an alert when Help is pressed, when a medicine is an hour late, and when Olo warns about a scam. Never the words of a question, the notes, the photos or the address.\n\nEverything is locked on this iPhone with a key only the carer's link holds. helius-olo.io passes the locked updates on and cannot read them.")
                }
            }
        }
        .navigationTitle("Share with a carer")
        .confirmationDialog("Stop sharing My Day? The carer will see nothing more, and what was sent is deleted.", isPresented: $confirmStop, titleVisibility: .visible) {
            Button("Stop sharing", role: .destructive) { Task { await share.stop() } }
        }
    }
}

// MARK: - Following, on the carer's phone

struct CarerItem: Identifiable {
    let id: Int
    let event: CarerEvent
    let alert: Bool
}

struct FollowedPerson: Codable, Identifiable, Equatable {
    var secret: CarerSecret
    var name: String?
    var id: String { secret.token }
}

@MainActor
final class CarerFollow: ObservableObject {
    static let shared = CarerFollow()
    private static let account = "olo.carer.following"
    @Published private(set) var people: [FollowedPerson] = []
    @Published private(set) var states: [String: CarerState] = [:]
    @Published private(set) var events: [String: [CarerItem]] = [:]
    /// Opens "People I look after" (a carer push was tapped, or an invite link opened).
    @Published var showing = false
    var api = OloAPI()
    private var deviceToken: String?

    init() {
        if let raw = Keychain.read(Self.account), let data = raw.data(using: .utf8),
           let list = try? JSONDecoder().decode([FollowedPerson].self, from: data) { people = list }
    }

    private func store() {
        if let data = try? JSONEncoder().encode(people) { Keychain.write(Self.account, String(decoding: data, as: UTF8.self)) }
    }

    func follow(_ s: CarerSecret) {
        if !people.contains(where: { $0.secret == s }) { people.append(FollowedPerson(secret: s)); store() }
        askForPush()
        Task { await refresh() }
    }

    func unfollow(_ p: FollowedPerson) {
        people.removeAll { $0.id == p.id }
        states[p.id] = nil
        events[p.id] = nil
        store()
    }

    func refresh() async {
        for p in people {
            guard let r = try? await api.carerRead(p.secret) else { continue }
            if let box = r.state, let st = CarerSeal.open(box, key: p.secret.key, as: CarerState.self) {
                states[p.id] = st
                if let i = people.firstIndex(where: { $0.id == p.id }), people[i].name != st.name { people[i].name = st.name; store() }
            }
            events[p.id] = r.events.reversed().compactMap { item in
                CarerSeal.open(item.box, key: p.secret.key, as: CarerEvent.self).map { CarerItem(id: item.id, event: $0, alert: item.kind == "alert") }
            }
        }
    }

    // Push: a carer is woken on an alert. The push says only that there is news.
    func askForPush() {
        guard !people.isEmpty else { return }
        Task {
            let ok = (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])) ?? false
            if ok { UIApplication.shared.registerForRemoteNotifications() }
        }
    }

    func registered(_ token: Data) {
        let hex = token.map { String(format: "%02x", $0) }.joined()
        deviceToken = hex
        #if DEBUG
        let sandbox = true
        #else
        let sandbox = false
        #endif
        for p in people { Task { try? await api.carerRegisterPush(p.secret, deviceToken: hex, sandbox: sandbox) } }
    }
}

struct CarerHomeView: View {
    @ObservedObject private var follow = CarerFollow.shared
    @State private var paste = ""
    @State private var problem: String?

    var body: some View {
        List {
            ForEach(follow.people) { p in
                Section { personRows(p) } header: { Text(follow.states[p.id]?.name ?? p.name ?? "Someone you look after").font(.title2.weight(.bold)).textCase(nil) }
            }
            Section {
                TextField("Paste the invite link", text: $paste).textInputAutocapitalization(.never).autocorrectionDisabled()
                Button("Add") {
                    if let s = CarerSecret.parse(paste) { follow.follow(s); paste = ""; problem = nil }
                    else { problem = "That is not a carer invite. It starts with https://helius-olo.io/carer#v1." }
                }
                .disabled(paste.isEmpty)
                if let problem { Text(problem).foregroundStyle(.red) }
            } header: { Text(follow.people.isEmpty ? "Follow someone's day" : "Add someone else") } footer: {
                Text("On their iPhone: My Day, For carers, Share with a carer. Scan the code with the Camera or open the link they send. Updates are locked on their phone and opened only on yours.")
            }
        }
        .navigationTitle("People I look after")
        .refreshable { await follow.refresh() }
        .task { await follow.refresh(); follow.askForPush() }
    }

    @ViewBuilder
    private func personRows(_ p: FollowedPerson) -> some View {
        if let s = follow.states[p.id] {
            VStack(alignment: .leading, spacing: 6) {
                if let n = s.now { Text("Now: \(n)").font(.title3.weight(.semibold)) }
                if let n = s.next { Text("Next: \(n.title) at \(n.time)").font(.title3) }
                if s.tasksTotal > 0 { Text("Ticked \(s.tasksDone) of \(s.tasksTotal) things to do") }
                Text("Asked Olo \(s.questions) question\(s.questions == 1 ? "" : "s") today\(s.topTopic.map { ", mostly about \($0)" } ?? "")")
                if s.help > 0 { Text("Pressed Help \(s.help == 1 ? "once" : "\(s.help) times")").foregroundStyle(.red).bold() }
                if s.scamWarnings > 0 { Text("Olo warned about a possible scam").foregroundStyle(.orange).bold() }
                if let at = ISO8601DateFormatter().date(from: s.updated) { Text("Updated \(at.formatted(.relative(presentation: .named)))").font(.caption).foregroundStyle(.secondary) }
            }
            .padding(.vertical, 4)
            ForEach(Array(s.doses.enumerated()), id: \.offset) { _, d in
                Label("\(d.name) at \(d.time): \(d.state == "taken" ? "taken at \(d.at ?? "")" : (d.state == "due" ? "not taken yet" : "later"))",
                      systemImage: d.state == "taken" ? "checkmark.circle.fill" : (d.state == "due" ? "exclamationmark.triangle.fill" : "clock"))
                    .foregroundStyle(d.state == "taken" ? .green : (d.state == "due" ? .orange : .secondary))
            }
        } else {
            Text("Nothing shared yet. Updates arrive while My Day is open on their phone.").foregroundStyle(.secondary)
        }
        ForEach(Array((follow.events[p.id] ?? []).prefix(15))) { item in
            VStack(alignment: .leading, spacing: 2) {
                Text(item.event.text).font(item.alert ? .body.weight(.semibold) : .body).foregroundStyle(item.alert ? .red : .primary)
                if let at = ISO8601DateFormatter().date(from: item.event.at) { Text(at.formatted(date: .abbreviated, time: .shortened)).font(.caption).foregroundStyle(.secondary) }
            }
        }
        Button("Stop following", role: .destructive) { follow.unfollow(p) }
    }
}

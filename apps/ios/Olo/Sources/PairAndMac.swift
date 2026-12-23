import MultipeerConnectivity
import OloKit
import SwiftUI
import UIKit

// Three things on the iPhone (23 December 2026):
// - OrganiseBanner: Olo files conversations into projects and folders, with Undo (olo-web organise.ts).
// - MacTasksView: ask Olo to do something on your Mac; the Mac asks you before it does it.
// - PairView: Olo pair mode. Tap two iPhones together (Apple's nearby link swaps a one-time code, over an
//   encrypted session) or type the code; then a pair chat, a shared project and memories kept together.

// MARK: - Organising

struct OrganiseBanner: View {
    @EnvironmentObject var model: AppModel
    @State private var result: OrganiseResult?
    @State private var working = false
    @State private var undone = false
    private static let lastKey = "olo.organise.last"

    var body: some View {
        Section {
            if let r = result, !r.moves.isEmpty, !undone {
                HStack {
                    Label(r.summary, systemImage: "sparkles").font(.subheadline)
                    Spacer()
                    if let batch = r.batchId {
                        Button("Undo") {
                            Task {
                                _ = try? await model.api.undoOrganise(batch)
                                undone = true
                                await model.loadConversations()
                            }
                        }
                        .buttonStyle(.borderless)
                    }
                }
            } else if undone {
                Text("Put back. Move things by hand and Olo learns where they go.").font(.subheadline).foregroundStyle(.secondary)
            } else {
                Button { Task { await run() } } label: {
                    Label(working ? "Tidying..." : (result == nil ? "Tidy with Olo" : "All tidy. Tidy again"), systemImage: "sparkles")
                }
                .disabled(working)
            }
        } footer: {
            Text("Olo files conversations into your projects and folders by topic, and learns from where you move things.")
        }
        .task {
            // By itself, at most every six hours.
            let last = UserDefaults.standard.double(forKey: Self.lastKey)
            if model.api.token != nil, Date().timeIntervalSince1970 - last > 6 * 3600 { await run() }
        }
    }

    private func run() async {
        guard model.api.token != nil, !working else { return }
        working = true
        defer { working = false }
        guard let r = try? await model.api.organise() else { return }
        UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: Self.lastKey)
        result = r
        undone = false
        if !r.moves.isEmpty { await model.loadConversations() }
    }
}

// MARK: - Your Mac

struct MacTasksView: View {
    @EnvironmentObject var model: AppModel
    @State private var kind: DeviceTask.Kind = .find
    @State private var request = ""
    @State private var tasks: [DeviceTask] = []
    @State private var problem: String?
    @State private var sending = false

    var body: some View {
        List {
            Section {
                Picker("What to do", selection: $kind) {
                    ForEach(DeviceTask.Kind.allCases, id: \.self) { k in Label(k.label, systemImage: k.symbol).tag(k) }
                }
                TextField(kind.hint, text: $request, axis: .vertical).lineLimit(1...4)
                    .keyboardType(kind == .open ? .URL : .default)
                    .textInputAutocapitalization(kind == .open ? .never : .sentences)
                Button {
                    Task { await send() }
                } label: { Label(sending ? "Sending..." : "Send to my Mac", systemImage: "laptopcomputer.and.arrow.down") }
                .disabled(request.trimmingCharacters(in: .whitespaces).isEmpty || sending)
                if let problem { Text(problem).foregroundStyle(.red) }
            } footer: {
                Text("The Olo app on your Mac, signed in to this account with \"Let my iPhone send tasks\" on, shows exactly what it will do and waits for you to press Allow there. It works only in the folders you chose on the Mac.")
            }
            if !tasks.isEmpty {
                Section("Tasks") {
                    ForEach(tasks) { t in
                        VStack(alignment: .leading, spacing: 4) {
                            Label(t.description, systemImage: t.kind.symbol).font(.subheadline.weight(.semibold))
                            Text(t.stateLine).font(.caption).foregroundStyle(t.state == "failed" || t.state == "declined" ? .red : .secondary)
                            if let r = t.result, !r.isEmpty { Text(r).font(.callout).textSelection(.enabled) }
                        }
                        .swipeActions {
                            if t.state == "queued" || t.state == "waiting" {
                                Button("Cancel", role: .destructive) { Task { try? await model.api.cancelTask(t.id); await load() } }
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("Your Mac")
        .refreshable { await load() }
        .task {
            await load()
            // While a task is open, look again every few seconds.
            while !Task.isCancelled {
                guard (try? await Task.sleep(for: .seconds(tasks.contains(where: \.isOpen) ? 5 : 30))) != nil else { return }
                await load()
            }
        }
    }

    private func load() async {
        guard model.api.token != nil else { problem = "Sign in first, with the same account as on your Mac."; return }
        if let list = try? await model.api.tasks() { tasks = list }
    }

    private func send() async {
        sending = true
        defer { sending = false }
        do {
            _ = try await model.api.sendTask(kind, request.trimmingCharacters(in: .whitespacesAndNewlines))
            request = ""
            problem = nil
            await load()
        } catch {
            problem = (error as? LocalizedError)?.errorDescription ?? "That could not be sent. Check you are signed in."
        }
    }
}

// MARK: - Pair mode: tapping two iPhones together

/// The nearby link: Apple's MultipeerConnectivity, encryption required. One phone shows itself with a fresh
/// one-time code; the other finds it, and once connected the code goes over the encrypted session.
@MainActor
final class NearbyPair: NSObject, ObservableObject, MCSessionDelegate, MCNearbyServiceAdvertiserDelegate, MCNearbyServiceBrowserDelegate {
    static let service = "olo-pair"
    @Published var found: [MCPeerID] = []
    @Published var status: String?
    @Published var receivedCode: String?
    private let me = MCPeerID(displayName: UIDevice.current.name)
    private var session: MCSession?
    private var advertiser: MCNearbyServiceAdvertiser?
    private var browser: MCNearbyServiceBrowser?
    private var codeToSend: String?

    /// This phone made the code: be found, and send the code to whoever connects.
    func offer(code: String, name: String) {
        stop()
        codeToSend = code
        let s = MCSession(peer: me, securityIdentity: nil, encryptionPreference: .required)
        s.delegate = self
        session = s
        let a = MCNearbyServiceAdvertiser(peer: me, discoveryInfo: ["name": String(name.prefix(30))], serviceType: Self.service)
        a.delegate = self
        a.startAdvertisingPeer()
        advertiser = a
        status = "Hold the other iPhone near and tap Find on it."
    }

    /// This phone joins: look for a phone offering a code.
    func look() {
        stop()
        let s = MCSession(peer: me, securityIdentity: nil, encryptionPreference: .required)
        s.delegate = self
        session = s
        let b = MCNearbyServiceBrowser(peer: me, serviceType: Self.service)
        b.delegate = self
        b.startBrowsingForPeers()
        browser = b
        status = "Looking for the other iPhone..."
    }

    func join(_ peer: MCPeerID) {
        guard let session, let browser else { return }
        browser.invitePeer(peer, to: session, withContext: nil, timeout: 20)
        status = "Connecting to \(peer.displayName)..."
    }

    func stop() {
        advertiser?.stopAdvertisingPeer(); advertiser = nil
        browser?.stopBrowsingForPeers(); browser = nil
        session?.disconnect(); session = nil
        found = []
    }

    // The phone with the code accepts the one invitation it is waiting for.
    nonisolated func advertiser(_ advertiser: MCNearbyServiceAdvertiser, didReceiveInvitationFromPeer peerID: MCPeerID, withContext context: Data?, invitationHandler: @escaping (Bool, MCSession?) -> Void) {
        Task { @MainActor in invitationHandler(self.codeToSend != nil, self.session) }
    }
    nonisolated func advertiser(_ advertiser: MCNearbyServiceAdvertiser, didNotStartAdvertisingPeer error: Error) {
        Task { @MainActor in self.status = "Olo could not use the nearby link. Allow Local Network for Olo in Settings, or type the code." }
    }
    nonisolated func browser(_ browser: MCNearbyServiceBrowser, foundPeer peerID: MCPeerID, withDiscoveryInfo info: [String: String]?) {
        Task { @MainActor in if !self.found.contains(peerID) { self.found.append(peerID) } }
    }
    nonisolated func browser(_ browser: MCNearbyServiceBrowser, lostPeer peerID: MCPeerID) {
        Task { @MainActor in self.found.removeAll { $0 == peerID } }
    }
    nonisolated func browser(_ browser: MCNearbyServiceBrowser, didNotStartBrowsingForPeers error: Error) {
        Task { @MainActor in self.status = "Olo could not use the nearby link. Allow Local Network for Olo in Settings, or type the code." }
    }
    nonisolated func session(_ session: MCSession, peer peerID: MCPeerID, didChange state: MCSessionState) {
        Task { @MainActor in
            if state == .connected, let code = self.codeToSend {
                try? session.send(Data(code.utf8), toPeers: [peerID], with: .reliable)
                self.status = "Code sent to \(peerID.displayName). Finishing on their iPhone..."
            }
        }
    }
    nonisolated func session(_ session: MCSession, didReceive data: Data, fromPeer peerID: MCPeerID) {
        let text = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.range(of: "^[A-Z2-9]{6}$", options: .regularExpression) != nil else { return }
        Task { @MainActor in self.receivedCode = text }
    }
    nonisolated func session(_ session: MCSession, didReceive stream: InputStream, withName streamName: String, fromPeer peerID: MCPeerID) {}
    nonisolated func session(_ session: MCSession, didStartReceivingResourceWithName resourceName: String, fromPeer peerID: MCPeerID, with progress: Progress) {}
    nonisolated func session(_ session: MCSession, didFinishReceivingResourceWithName resourceName: String, fromPeer peerID: MCPeerID, at localURL: URL?, withError error: Error?) {}
}

struct PairView: View {
    @EnvironmentObject var model: AppModel
    @StateObject private var nearby = NearbyPair()
    @AppStorage("olo.pair.myName") private var myName = ""
    @State private var pairs: [OloPair] = []
    @State private var code: PairCode?
    @State private var typed = ""
    @State private var problem: String?
    @State private var joining = false

    var body: some View {
        List {
            Section {
                HStack(spacing: 14) {
                    OloFace(mood: .happy, size: 64, animated: false)
                    Text("Link your Olo with someone close. You get a pair chat where Olo plans for both of you, a shared project, and memories you keep together.")
                        .font(.subheadline)
                }
            }
            ForEach(pairs) { p in
                NavigationLink { PairDetailView(pair: p, reload: { await load() }) } label: {
                    Label("\(p.myName) and \(p.partnerName)", systemImage: "heart.circle.fill").font(.headline)
                }
            }
            Section {
                TextField("Your name, as your pair knows you", text: $myName)
                Button { Task { await makeCode() } } label: { Label("Tap phones: show my code", systemImage: "iphone.radiowaves.left.and.right") }
                    .disabled(myName.trimmingCharacters(in: .whitespaces).isEmpty)
                Button { nearby.look() } label: { Label("Tap phones: find their iPhone", systemImage: "magnifyingglass") }
                    .disabled(myName.trimmingCharacters(in: .whitespaces).isEmpty)
                if let code {
                    Text(code.code).font(.system(size: 40, weight: .bold, design: .monospaced)).kerning(6).frame(maxWidth: .infinity)
                        .accessibilityLabel("Your code is \(code.code.map(String.init).joined(separator: " "))")
                }
                ForEach(nearby.found, id: \.self) { peer in
                    Button { nearby.join(peer) } label: { Label("Pair with \(peer.displayName)", systemImage: "iphone") }
                }
                if let s = nearby.status { Text(s).font(.footnote).foregroundStyle(.secondary) }
            } header: { Text("Pair with someone") } footer: {
                Text("One of you shows a code, the other finds their iPhone nearby. Or type the code below. Codes work once, for 10 minutes.")
            }
            Section {
                HStack {
                    TextField("Their code", text: $typed).textInputAutocapitalization(.characters).autocorrectionDisabled().font(.title3.monospaced())
                    Button("Pair") { Task { await accept(typed) } }.disabled(typed.count < 6 || myName.isEmpty || joining)
                }
                if let problem { Text(problem).foregroundStyle(.red) }
            } footer: { Text("Your own memories go into the pair chat only if you turn on sharing. Either of you can unpair at any time.") }
        }
        .navigationTitle("Olo pair mode")
        .task { await load() }
        .onDisappear { nearby.stop() }
        .onChange(of: nearby.receivedCode) { _, c in if let c { Task { await accept(c) } } }
    }

    private func load() async { if let list = try? await model.api.pairs() { pairs = list } }

    private func makeCode() async {
        guard model.api.token != nil else { problem = "Sign in first."; return }
        do {
            let c = try await model.api.pairInvite(name: myName)
            code = c
            nearby.offer(code: c.code, name: myName)
            // Look for the new pair while the code is on screen.
            for _ in 0..<60 {
                guard (try? await Task.sleep(for: .seconds(5))) != nil else { return }
                let before = pairs.count
                await load()
                if pairs.count > before { code = nil; nearby.stop(); nearby.status = "Paired."; UINotificationFeedbackGenerator().notificationOccurred(.success); return }
            }
        } catch { problem = "A code could not be made. Check you are signed in." }
    }

    private func accept(_ raw: String) async {
        joining = true
        defer { joining = false }
        do {
            _ = try await model.api.pairAccept(code: raw.uppercased(), name: myName)
            typed = ""
            problem = nil
            nearby.stop()
            nearby.status = "Paired."
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            await load()
        } catch {
            problem = (error as? LocalizedError)?.errorDescription ?? "That code did not work."
        }
    }
}

struct PairDetailView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State var pair: OloPair
    var reload: () async -> Void
    @State private var memories: [PairMemory] = []
    @State private var note = ""
    @State private var confirmUnpair = false

    var body: some View {
        List {
            Section {
                Button { Task { await openChat() } } label: { Label("Open our pair chat", systemImage: "bubble.left.and.bubble.right.fill") }
            } footer: { Text("In the pair chat Olo plans for both of you, with your shared project. It is in your conversations, in the folder Pair.") }
            Section {
                Toggle("Share my memories with \(pair.partnerName)", isOn: Binding(get: { pair.iShare }, set: { v in
                    pair.iShare = v
                    Task { try? await model.api.pairSharing(pair.id, share: v) }
                }))
                Text(pair.theyShare ? "\(pair.partnerName) shares their memories in the pair chat." : "\(pair.partnerName) has not turned on sharing.")
                    .font(.footnote).foregroundStyle(.secondary)
            } footer: { Text("When on, what Olo remembers about you can help in the pair chat, for example that you are vegetarian. Off by default.") }
            Section("Kept together") {
                ForEach(memories) { m in Text(m.content) }
                    .onDelete { idx in
                        for i in idx { let m = memories[i]; Task { try? await model.api.pairForget(pair.id, memoryId: m.id); await load() } }
                    }
                HStack {
                    TextField("Something to keep for both of you", text: $note)
                    Button("Keep") { Task { try? await model.api.pairRemember(pair.id, note); note = ""; await load() } }.disabled(note.isEmpty)
                }
            }
            Section { Button("Unpair", role: .destructive) { confirmUnpair = true } }
        }
        .navigationTitle(pair.partnerName)
        .task { await load() }
        .confirmationDialog("Unpair from \(pair.partnerName)?", isPresented: $confirmUnpair, titleVisibility: .visible) {
            Button("Unpair", role: .destructive) { Task { try? await model.api.unpair(pair.id); await reload(); dismiss() } }
        }
    }

    private func load() async { if let list = try? await model.api.pairMemories(pair.id) { memories = list } }

    private func openChat() async {
        guard let id = pair.conversationId else { return }
        await model.loadConversations()
        if let c = model.conversations.first(where: { $0.id == id }) { await model.open(c); model.showOloTab = true; return }
        await model.loadSharedWithMe()
        if let s = model.sharedWithMe.first(where: { $0.id == id }) { await model.openShared(s); model.showOloTab = true }
    }
}

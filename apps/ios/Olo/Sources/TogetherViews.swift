import OloKit
import SwiftUI

// Circles, building together and the Helius Foundation pledge on the iPhone (helius-olo.io v92).

/// Share your plan: a Growth subscriber's circle, or the circle you are in, or how to join one.
struct CircleView: View {
    @EnvironmentObject var model: AppModel
    @State private var info: CircleInfo?
    @State private var loading = true
    @State private var problem: String?
    @State private var shareItem: IdentifiedText?
    @State private var code = ""
    @State private var working = false
    @State private var confirmClose = false

    var body: some View {
        List {
            if loading && info == nil {
                Section { ProgressView() }
            } else if !model.signedIn {
                Section {
                    Text("Sign in with your email to share a plan or join a circle.").foregroundStyle(.secondary)
                    Button("Sign in") { model.showSignIn = true }
                }
            } else if let info, !info.available {
                Section { Text("Circles are not set up on the server yet.").foregroundStyle(.secondary) }
            } else if let circle = info?.circle {
                circleSection(circle)
            } else {
                startOrJoin
            }
            if let problem { Section { Text(problem).font(.footnote).foregroundStyle(.red) } }
            Section {
                ImpactLine()
            }
        }
        .navigationTitle("Share your plan")
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
        .refreshable { await load() }
        .sheet(item: $shareItem) { item in ActivityView(items: [item.text]) }
        .confirmationDialog("Close the circle?", isPresented: $confirmClose, titleVisibility: .visible) {
            Button("Close circle", role: .destructive) { run { try await model.api.circleClose() } }
        } message: { Text("Everyone goes back to their own plan. Their conversations stay theirs.") }
    }

    private func circleTitle(_ circle: CircleSummary) -> String {
        if circle.isOwner { return "Your circle" }
        let owner = circle.ownerEmail ?? "Someone"
        return "\(owner)'s circle"
    }

    @ViewBuilder private func circleSection(_ circle: CircleSummary) -> some View {
        Section {
            if let line = info?.allowanceLine { Text(line).font(.subheadline) }
            ForEach(circle.members) { m in
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(m.label + (m.id == circle.members.first?.id ? " (pays for the plan)" : ""))
                        Text("\(m.messagesLast30Days) messages in the last 30 days").font(.footnote).foregroundStyle(.secondary)
                    }
                    Spacer()
                }
                .swipeActions {
                    if circle.isOwner, !m.isYou, !m.userId.isEmpty {
                        Button("Remove", role: .destructive) { run { try await model.api.circleRemove(userId: m.userId) } }
                    }
                }
            }
        } header: { Text(circleTitle(circle)) } footer: {
            Text(circle.isOwner
                 ? "Everyone here uses your Growth plan's messages. You see how many each person sent; you never see their conversations. Swipe left to remove someone."
                 : "You use this Growth plan's messages while you are in the circle. The owner sees how many messages you sent, never what you asked.")
        }
        Section {
            if circle.isOwner {
                Button {
                    run { let link = try await model.api.circleInvite(); shareItem = IdentifiedText(text: link.message(circle: true)) }
                } label: { Label(circle.full ? "The circle is full" : "Invite someone", systemImage: "person.badge.plus") }
                .disabled(circle.full || working)
                Button("Close the circle", role: .destructive) { confirmClose = true }
            } else {
                Button("Leave the circle", role: .destructive) { run { try await model.api.circleLeave() } }
            }
        } footer: {
            if circle.isOwner { Text("Each invite is a link that works once, for seven days. The person signs in to Olo with their email and taps it, or types its code here.") }
        }
    }

    @ViewBuilder private var startOrJoin: some View {
        Section {
            if info?.canCreate == true {
                Text("Share your Growth plan's messages with up to 4 people. You pay; they never do.").font(.subheadline)
                Button { run { try await model.api.circleCreate() } } label: { Label("Start a circle", systemImage: "person.3") }.disabled(working)
            } else {
                Text("Growth subscribers can share their plan with up to 4 people. Upgrade to Growth to start a circle, or join someone's with the code they sent you.").font(.subheadline)
                Button("See plans") { model.showPlans = true }
            }
        } header: { Text("Your circle") }
        Section {
            TextField("Code or link from the invite", text: $code).textInputAutocapitalization(.never).autocorrectionDisabled()
            Button("Join the circle") {
                guard let c = JoinInvite.code(from: code) else { problem = "That does not look like an invite code."; return }
                Task {
                    working = true
                    problem = await model.accept(.circle(c))
                    working = false
                    code = ""
                    await load()
                }
            }
            .disabled(code.trimmingCharacters(in: .whitespaces).isEmpty || working)
        } header: { Text("Have an invite?") }
    }

    private func load() async {
        loading = true
        defer { loading = false }
        guard model.signedIn else { return }
        do { info = try await model.api.circleMine(); problem = nil } catch { problem = error.localizedDescription }
    }

    private func run(_ work: @escaping @MainActor () async throws -> Void) {
        Task {
            working = true
            do { try await work(); problem = nil } catch { problem = error.localizedDescription }
            await load()
            await model.refreshEntitlement()
            working = false
        }
    }
}

/// Join a shared conversation with the code someone sent.
struct JoinConversationView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var code = ""
    @State private var note: String?
    @State private var working = false

    var body: some View {
        List {
            Section {
                TextField("Code or link from the invite", text: $code).textInputAutocapitalization(.never).autocorrectionDisabled()
                Button("Join") {
                    guard let c = JoinInvite.code(from: code) else { note = "That does not look like an invite code."; return }
                    Task {
                        working = true
                        note = await model.accept(.together(c))
                        working = false
                        code = ""
                    }
                }
                .disabled(code.trimmingCharacters(in: .whitespaces).isEmpty || working)
            } footer: {
                Text("Someone invited you to build together in one of their conversations. You both see the whole conversation and Olo answers you both. Your messages count against your own plan.")
            }
            if let note { Section { Text(note).font(.footnote) } }
            if !model.sharedWithMe.isEmpty {
                Section("Shared with you") {
                    ForEach(model.sharedWithMe) { s in
                        Button {
                            Task { await model.openShared(s); model.chatTabRequests += 1 }
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(s.title).foregroundStyle(.primary)
                                Text("With \(s.ownerLabel)").font(.footnote).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("Build together")
        .navigationBarTitleDisplayMode(.inline)
        .task { await model.loadSharedWithMe() }
    }
}

/// The line under plans and in Settings: what the pledge is, and where the figures are.
struct ImpactLine: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(FoundationPledge.line, systemImage: "leaf").font(.footnote)
            Link("See the figures", destination: FoundationPledge.url).font(.footnote.weight(.semibold))
        }
    }
}

/// The people in a shared conversation, above the messages, with an invite button for the owner.
struct TogetherBar: View {
    @EnvironmentObject var model: AppModel
    @State private var shareItem: IdentifiedText?

    var body: some View {
        if let people = model.people {
            HStack(spacing: 8) {
                Image(systemName: "person.2.fill").font(.caption)
                Text("Building with " + people.people.filter { !$0.isYou }.map(\.label).joined(separator: ", "))
                    .font(.caption.weight(.medium)).lineLimit(1)
                Spacer()
                if people.owner {
                    Button("Invite") { Task { if let link = await model.inviteToBuild() { shareItem = IdentifiedText(text: link.message(circle: false)) } } }.font(.caption.weight(.semibold))
                }
            }
            .padding(.horizontal, 12).padding(.vertical, 6)
            .background(Color.accentColor.opacity(0.12))
            .sheet(item: $shareItem) { item in ActivityView(items: [item.text]) }
        }
    }
}

/// A piece of text for a share sheet presented with sheet(item:).
struct IdentifiedText: Identifiable {
    let id = UUID()
    let text: String
}

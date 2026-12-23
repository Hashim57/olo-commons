import AppKit
import SwiftUI
import OloKit

// Circles, building together and the Helius Foundation pledge on the Mac (helius-olo.io v92),
// in the same words as the iPhone app.

/// The people in a shared conversation, above the messages, with Invite for the owner.
struct TogetherBar: View {
    let conversationId: UUID
    var onInvite: () -> Void
    @Environment(AppModel.self) private var model

    var body: some View {
        if model.togetherFor == conversationId, let people = model.togetherPeople, people.shared {
            let others = people.people.filter { !$0.isYou }
            HStack(spacing: 8) {
                Image(systemName: "person.2.fill").font(.caption)
                Text("Building with " + others.map(\.label).joined(separator: ", "))
                    .font(.caption.weight(.medium)).lineLimit(1)
                Spacer(minLength: 8)
                if people.owner {
                    Button("Invite", action: onInvite).font(.caption.weight(.semibold))
                    let removable = others.filter { !$0.userId.isEmpty }
                    if !removable.isEmpty {
                        Menu {
                            ForEach(removable) { p in
                                Button("Remove \(p.label)") { Task { await model.removeFromConversation(p, in: conversationId) } }
                            }
                        } label: {
                            Image(systemName: "ellipsis.circle")
                        }
                        .menuStyle(.borderlessButton).fixedSize()
                        .help("Take someone out of this conversation")
                    }
                }
            }
            .buttonStyle(.borderless)
            .padding(.horizontal, 14).padding(.vertical, 6)
            .frame(maxWidth: .infinity)
            .background(Color.accentColor.opacity(0.12))
        }
    }
}

/// An invite's text with Copy and Share, for a circle or a conversation.
struct InviteTextBox: View {
    let text: String
    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(text)
                .font(.callout).textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(10)
                .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 8))
            HStack(spacing: 10) {
                Button(copied ? "Copied" : "Copy") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(text, forType: .string)
                    copied = true
                }
                ShareLink(item: text) { Label("Share...", systemImage: "square.and.arrow.up") }
                Spacer()
            }
        }
    }
}

/// The sheet for an invite to build together, made from a conversation.
struct InviteSheet: View {
    let text: String
    var onDone: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Invite someone to build together").font(.title2.weight(.semibold))
            Text("Send this to a friend or colleague. They sign in to Olo with their email and open the link, or type the code in Settings. You both see the whole conversation and Olo answers you both. Their messages count against their own plan.")
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            InviteTextBox(text: text)
            Text("The link works once, for seven days.").font(.caption).foregroundStyle(.secondary)
            HStack {
                Spacer()
                Button("Done", action: onDone).keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 460)
    }
}

/// The pledge, and where the figures are: under the plans and in Settings.
struct ImpactLine: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(FoundationPledge.line, systemImage: "leaf").font(.callout)
                .help(FoundationPledge.detail)
            Link("See the figures", destination: FoundationPledge.url).font(.callout.weight(.semibold))
        }
    }
}

/// Settings > Sharing: share your plan (a circle), join a circle or a conversation, and the pledge.
struct SharingSettings: View {
    @Environment(AppModel.self) private var model
    @State private var info: CircleInfo?
    @State private var loading = false
    @State private var working = false
    @State private var problem: String?
    @State private var note: String?
    @State private var invite: InviteLink?
    @State private var circleCode = ""
    @State private var conversationCode = ""
    @State private var confirmClose = false
    @State private var confirmLeave = false
    @State private var removing: CircleMember?

    private var signedIn: Bool { model.user?.email != nil }

    var body: some View {
        Form {
            if !signedIn {
                Section("Share your plan") {
                    Text("Sign in with your email to share a plan, join a circle or build together.")
                        .fixedSize(horizontal: false, vertical: true)
                    Button("Sign In...") { model.showSignIn = true; model.showMainWindow() }
                }
            } else {
                circleSections
                buildTogether
            }
            if let note { Text(note).font(.callout).fixedSize(horizontal: false, vertical: true) }
            if let problem { Text(problem).font(.callout).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true) }
            Section("The Helius Foundation") {
                ImpactLine()
            }
        }
        .task(id: model.user?.email) { await load() }
        .confirmationDialog("Close the circle?", isPresented: $confirmClose) {
            Button("Close Circle", role: .destructive) { run { try await model.api.circleClose() } }
            Button("Cancel", role: .cancel) {}
        } message: { Text("Everyone goes back to their own plan. Their conversations stay theirs.") }
        .confirmationDialog("Leave the circle?", isPresented: $confirmLeave) {
            Button("Leave", role: .destructive) { run { try await model.api.circleLeave() } }
            Button("Cancel", role: .cancel) {}
        } message: { Text("You go back to your own plan. Your conversations stay yours.") }
        .confirmationDialog(Text(removeTitle),
                            isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } })) {
            Button("Remove", role: .destructive) {
                if let m = removing { run { try await model.api.circleRemove(userId: m.userId) } }
                removing = nil
            }
            Button("Cancel", role: .cancel) { removing = nil }
        } message: { Text("They go back to their own plan. Their conversations stay theirs.") }
    }

    // MARK: Circle

    @ViewBuilder private var circleSections: some View {
        if loading && info == nil {
            Section("Share your plan") { ProgressView().controlSize(.small) }
        } else if let info, !info.available {
            Section("Share your plan") { Text("Circles are not set up on the server yet.").foregroundStyle(.secondary) }
        } else if let circle = info?.circle {
            circleSection(circle)
        } else {
            startOrJoin
        }
    }

    private var removeTitle: String {
        let who = removing?.label ?? "this person"
        return "Remove \(who) from the circle?"
    }

    private func circleTitle(_ circle: CircleSummary) -> String {
        if circle.isOwner { return "Your circle" }
        let owner = circle.ownerEmail ?? "Someone"
        return "\(owner)'s circle"
    }

    @ViewBuilder private func circleSection(_ circle: CircleSummary) -> some View {
        Section(circleTitle(circle)) {
            if let line = info?.allowanceLine { Text(line) }
            ForEach(circle.members) { m in
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(m.label + (m.id == circle.members.first?.id ? " (pays for the plan)" : "")).lineLimit(1)
                        Text(messagesLine(m.messagesLast30Days)).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if circle.isOwner, !m.isYou, !m.userId.isEmpty {
                        Button("Remove...") { removing = m }.disabled(working)
                    }
                }
            }
            Text(circle.isOwner
                 ? "Everyone here uses your Growth plan's messages. You see how many each person sent. You never see their conversations."
                 : "You use this Growth plan's messages while you are in the circle. The owner sees how many messages you sent, never what you asked.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        Section {
            if circle.isOwner {
                HStack {
                    Button(circle.full ? "The circle is full" : "Invite Someone") {
                        run { invite = try await model.api.circleInvite() }
                    }
                    .disabled(circle.full || working)
                    Spacer()
                    Button("Close the Circle...", role: .destructive) { confirmClose = true }.disabled(working)
                }
                if let invite {
                    InviteTextBox(text: invite.message(circle: true))
                }
                Text("Each invite is a link that works once, for seven days. The person signs in to Olo with their email and opens it, or types its code in Settings.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            } else {
                Button("Leave the Circle...", role: .destructive) { confirmLeave = true }.disabled(working)
            }
        }
    }

    @ViewBuilder private var startOrJoin: some View {
        Section("Share your plan") {
            if info?.canCreate == true {
                Text("Share your Growth plan's messages with up to 4 people. You pay; they never do.")
                    .fixedSize(horizontal: false, vertical: true)
                Button("Start a Circle") { run { try await model.api.circleCreate() } }.disabled(working)
            } else {
                Text("Growth subscribers can share their plan with up to 4 people. Move to Growth to start a circle, or join one with the code you were sent.")
                    .fixedSize(horizontal: false, vertical: true)
                Button("See Plans...") { model.openSubscribe() }
            }
        }
        Section("Join a circle") {
            TextField("Invite code", text: $circleCode, prompt: Text("Code or link from the invite"))
            Button("Join the Circle") { join(circle: true) }
                .disabled(circleCode.trimmingCharacters(in: .whitespaces).isEmpty || working)
        }
    }

    // MARK: Building together

    private var buildTogether: some View {
        Section("Build together") {
            Text("Someone invited you into one of their conversations? Enter the code or link they sent. You both see the whole conversation and Olo answers you both. Your messages count against your own plan.")
                .font(.callout).fixedSize(horizontal: false, vertical: true)
            TextField("Invite code", text: $conversationCode, prompt: Text("Code or link from the invite"))
            Button("Join the Conversation") { join(circle: false) }
                .disabled(conversationCode.trimmingCharacters(in: .whitespaces).isEmpty || working)
            Text("To invite someone, open one of your conversations and choose Invite in the toolbar. Conversations shared with you are listed in the sidebar.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: Actions

    private func messagesLine(_ n: Int) -> String {
        n == 1 ? "1 message in the last 30 days" : "\(n.formatted()) messages in the last 30 days"
    }

    private func join(circle: Bool) {
        let typed = circle ? circleCode : conversationCode
        guard let code = JoinInvite.code(from: typed) else { problem = "That does not look like an invite code."; return }
        Task {
            working = true
            problem = nil
            note = await model.accept(circle ? .circle(code) : .together(code))
            if circle { circleCode = "" } else { conversationCode = "" }
            working = false
            await load()
        }
    }

    private func load() async {
        guard signedIn, model.canReachCloud else { info = nil; return }
        loading = true
        defer { loading = false }
        do {
            info = try await model.api.circleMine()
            problem = nil
        } catch {
            problem = error.localizedDescription
        }
    }

    private func run(_ work: @escaping @MainActor () async throws -> Void) {
        Task {
            working = true
            note = nil
            do { try await work(); problem = nil } catch { problem = error.localizedDescription }
            await load()
            await model.refreshEntitlement()
            working = false
        }
    }
}

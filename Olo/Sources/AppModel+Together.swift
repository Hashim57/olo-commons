import Foundation
import OloKit

/// Building together (a conversation shared with friends or colleagues) and circles (a Growth plan
/// shared with up to four people) on the Mac, as on the iPhone (helius-olo.io v92). The stored
/// properties live in AppModel.swift; everything else is here.
extension AppModel {
    private static let sharedKey = "together.shared.v1"

    /// The list as it was last seen, so the copies of shared conversations are known offline too.
    static func savedSharedWithMe() -> [SharedConversation] {
        guard let data = UserDefaults.standard.data(forKey: sharedKey) else { return [] }
        return (try? JSONDecoder().decode([SharedConversation].self, from: data)) ?? []
    }

    private func saveSharedWithMe() {
        if let data = try? JSONEncoder().encode(sharedWithMe) { UserDefaults.standard.set(data, forKey: AppModel.sharedKey) }
    }

    /// Server ids of the conversations other people shared with you: listed under "Shared with you",
    /// not among your own.
    var sharedServerIds: Set<Int> { Set(sharedWithMe.map(\.id)) }

    /// Signing out forgets all of it.
    func resetTogether() {
        togetherPeople = nil
        togetherFor = nil
        sharedWithMe = []
        turnAuthors = [:]
        invitedConversations = []
        pendingInvite = nil
        UserDefaults.standard.removeObject(forKey: AppModel.sharedKey)
    }

    // MARK: Messages

    /// Puts the server's messages in a conversation. A message already here keeps its turn's id, so the
    /// thread does not redraw; in a shared conversation each other person's message keeps their name.
    /// Answers made on this Mac (offline or by the Commons) that the server does not have stay at the end.
    func applyMessages(_ msgs: [Message], to id: UUID) {
        guard let c = conversation(id) else { return }
        let localOnly = c.turns.filter { $0.serverMessageId == nil && $0.origin != nil && $0.origin != .olo }
        var known: [Int: UUID] = [:]
        for t in c.turns { if let m = t.serverMessageId { known[m] = t.id } }
        var authors = turnAuthors
        for t in c.turns { authors[t.id] = nil }
        var turns: [Turn] = []
        for m in msgs where m.role != "system" {
            var t = Turn(message: m)
            if let existing = known[m.id] { t.id = existing }
            if m.role == "user", let a = m.author, !a.isEmpty { authors[t.id] = a }
            turns.append(t)
        }
        turnAuthors = authors
        update(id) { $0.turns = turns + localOnly }
    }

    // MARK: Building together

    /// Runs while a conversation is on screen (ChatView's task) and ends with it: who is in it, and while
    /// it is shared, what the others write, every four seconds.
    func followTogether(_ id: UUID) async {
        await refreshTogether(id)
        var tick = 0
        while !Task.isCancelled {
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            if Task.isCancelled { break }
            tick += 1
            let shared = togetherFor == id && (togetherPeople?.shared ?? false)
            guard shared || invitedConversations.contains(id) else { continue }
            // Every 20 seconds, whether someone joined or left.
            if tick % 5 == 0 || !shared { await refreshTogether(id) }
            await pullNewMessages(id)
        }
        if togetherFor == id {
            togetherFor = nil
            togetherPeople = nil
        }
    }

    /// Who is in a conversation. Never asked for a private chat or one only on this Mac.
    func refreshTogether(_ id: UUID) async {
        guard let c = conversation(id), let sid = c.serverId, !c.isPrivate, canReachCloud, api.token != nil else {
            if togetherFor == id { togetherPeople = nil }
            togetherFor = id
            return
        }
        // On failure (offline, or an older server) what was known stays.
        guard let found = try? await api.togetherPeople(conversationId: sid), selection == id else { return }
        togetherFor = id
        togetherPeople = found
    }

    /// Fills the conversation with the server's messages when it has more than this Mac, unless something
    /// is being sent in it.
    func pullNewMessages(_ id: UUID) async {
        guard answering[id] == nil, canReachCloud, let sid = conversation(id)?.serverId else { return }
        guard let msgs = try? await api.messages(conversationId: sid), answering[id] == nil, let c = conversation(id) else { return }
        let here = c.turns.filter { !($0.serverMessageId == nil && $0.origin != nil && $0.origin != .olo) }.count
        guard msgs.filter({ $0.role != "system" }).count > here else { return }
        applyMessages(msgs, to: id)
        update(id) { $0.updatedAt = Date() }
        persist()
    }

    /// A single-use link to invite someone into a conversation. Only for one on helius-olo.io, never a private chat.
    func inviteToBuild(_ id: UUID) async -> InviteLink? {
        guard user?.email != nil else {
            showSignIn = true
            showMainWindow()
            banner = "Sign in first, so the people you invite can see who you are."
            return nil
        }
        guard let c = conversation(id), !c.isPrivate, let sid = c.serverId else {
            banner = conversation(id)?.isPrivate == true
                ? "A private chat cannot be shared. Start a new conversation without Private."
                : "Ask Olo something first, then invite people into the conversation."
            return nil
        }
        do {
            let link = try await api.togetherInvite(conversationId: sid)
            invitedConversations.insert(id)
            return link
        } catch {
            banner = error.localizedDescription
            return nil
        }
    }

    func loadSharedWithMe() async {
        guard canReachCloud, api.token != nil else { return }
        guard let list = try? await api.sharedConversations() else { return }
        sharedWithMe = list
        for s in list {
            if let i = conversations.firstIndex(where: { $0.serverId == s.id }) { conversations[i].title = s.title }
        }
        saveSharedWithMe()
    }

    /// Opens a conversation someone shared with you: the copy on this Mac, or a new one filled from the server.
    func openShared(_ shared: SharedConversation) {
        if let c = conversations.first(where: { $0.serverId == shared.id }) { open(c.id); return }
        let c = LocalConversation(serverId: shared.id, title: shared.title, updatedAt: ISO8601.parse(shared.updatedAt) ?? Date())
        conversations.insert(c, at: 0)
        open(c.id)
    }

    /// Leaves a conversation someone shared with you; the copy on this Mac goes too.
    func leaveShared(_ shared: SharedConversation) async {
        do {
            try await api.togetherLeave(conversationId: shared.id)
        } catch {
            banner = error.localizedDescription
            return
        }
        sharedWithMe.removeAll { $0.id == shared.id }
        saveSharedWithMe()
        if let c = conversations.first(where: { $0.serverId == shared.id }) { delete(c.id) }
        banner = "You left \"\(shared.title)\"."
    }

    /// The owner takes someone out of a conversation.
    func removeFromConversation(_ person: TogetherPerson, in id: UUID) async {
        guard let sid = conversation(id)?.serverId, !person.userId.isEmpty else { return }
        do {
            try await api.togetherRemove(conversationId: sid, userId: person.userId)
            await refreshTogether(id)
        } catch {
            banner = error.localizedDescription
        }
    }

    // MARK: Invites

    /// An invite from a link or a typed code. Returns a line to show.
    func accept(_ invite: JoinInvite) async -> String {
        guard user?.email != nil else {
            pendingInvite = invite
            showSignIn = true
            showMainWindow()
            return "Sign in with your email, then the invite is accepted."
        }
        guard canReachCloud else { return "Olo needs a connection to accept an invite. Try again when the Mac is online." }
        do {
            switch invite {
            case .circle(let code):
                try await api.circleAccept(code: code)
                await refreshEntitlement()
                return "You are in the circle. You now use its Growth plan."
            case .together(let code):
                let joined = try await api.togetherAccept(code: code)
                await loadSharedWithMe()
                if !sharedWithMe.contains(where: { $0.id == joined.conversationId }) {
                    sharedWithMe.insert(SharedConversation(id: joined.conversationId, title: joined.title, ownerLabel: ""), at: 0)
                    saveSharedWithMe()
                }
                if let shared = sharedWithMe.first(where: { $0.id == joined.conversationId }) { openShared(shared) }
                showMainWindow()
                return "You joined \"\(joined.title)\". Ask away: everyone in it sees the conversation."
            }
        } catch {
            return error.localizedDescription
        }
    }

    /// Accepts an invite that arrived before sign-in, once signed in.
    func acceptPendingInvite() async {
        guard user?.email != nil, let invite = pendingInvite else { return }
        pendingInvite = nil
        banner = await accept(invite)
    }
}

import Foundation
import OloKit

/// Building together and circles on the iPhone (helius-olo.io v92).
extension AppModel {
    /// Who is in the open conversation; nil when it is not shared or there is none.
    func refreshPeople() async {
        guard let id = conversationId, !isPrivate, api.token != nil else { people = nil; stopPolling(); return }
        let found = try? await api.togetherPeople(conversationId: id)
        guard conversationId == id else { return }
        people = (found?.shared ?? false) ? found : nil
        if people != nil { startPolling() } else { stopPolling() }
    }

    /// While a shared conversation is open, what the others write appears within a few seconds.
    func startPolling() {
        guard pollTask == nil else { return }
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 4_000_000_000)
                guard let self, !Task.isCancelled else { return }
                await self.pullNewMessages()
            }
        }
    }

    func stopPolling() {
        pollTask?.cancel()
        pollTask = nil
    }

    /// Adds messages the others wrote (and Olo's answers to them) since the last look.
    func pullNewMessages() async {
        guard let id = conversationId, people != nil, !sending else { return }
        guard let messages = try? await api.messages(conversationId: id), conversationId == id, !sending else { return }
        guard messages.count > items.count else { return }
        items = messages.map { m in
            ChatItem(role: m.role == "user" ? "user" : "assistant", text: m.content, verification: m.verification, sources: m.sources ?? [], author: m.author)
        }
    }

    /// A single-use link to invite someone into this conversation.
    func inviteToBuild() async -> InviteLink? {
        guard signedIn else { showSignIn = true; banner = "Sign in first, so the people you invite can see who you are."; return nil }
        guard let id = conversationId, !isPrivate else {
            banner = isPrivate ? "A private chat cannot be shared. Turn off Private and start a new conversation." : "Ask Olo something first, then invite people into the conversation."
            return nil
        }
        do { return try await api.togetherInvite(conversationId: id) } catch { banner = error.localizedDescription; return nil }
    }

    func loadSharedWithMe() async {
        guard api.token != nil else { sharedWithMe = []; return }
        if let list = try? await api.sharedConversations() { sharedWithMe = list }
    }

    func openShared(_ shared: SharedConversation) async {
        isPrivate = false
        await open(Conversation(id: shared.id, title: shared.title, createdAt: shared.joinedAt, updatedAt: shared.updatedAt))
    }

    /// An invite from a link or a typed code. Returns a line to show.
    func accept(_ invite: JoinInvite) async -> String {
        guard signedIn else {
            pendingInvite = invite
            showSignIn = true
            return "Sign in with your email, then the invite is accepted."
        }
        do {
            switch invite {
            case .circle(let code):
                try await api.circleAccept(code: code)
                await refreshEntitlement()
                return "You are in the circle. You now use its Growth plan."
            case .together(let code):
                let joined = try await api.togetherAccept(code: code)
                await loadSharedWithMe()
                if let shared = sharedWithMe.first(where: { $0.id == joined.conversationId }) {
                    await openShared(shared)
                } else {
                    await openShared(SharedConversation(id: joined.conversationId, title: joined.title, ownerLabel: ""))
                }
                chatTabRequests += 1
                return "You joined \"\(joined.title)\". Ask away: everyone in it sees the conversation."
            }
        } catch {
            return error.localizedDescription
        }
    }

    /// Accepts an invite that arrived before sign-in, once signed in.
    func acceptPendingInvite() async {
        guard signedIn, let invite = pendingInvite else { return }
        pendingInvite = nil
        banner = await accept(invite)
    }
}

import Foundation
import OloKit
import SwiftUI

/// One bubble in the conversation.
struct ChatItem: Identifiable, Equatable {
    let id = UUID()
    var role: String            // "user" or "assistant"
    var text: String
    var status: String?
    var verification: AnswerVerification?
    var sources: [Source] = []
    var followUps: [String] = []
    var notices: [String] = []
    /// Files the answer produced, and the names of the files that went with the question.
    var artifacts: [Artifact] = []
    var attached: [String] = []
    /// A build that outran the live answer and carries on in the background.
    var buildJobId: String?
    var streaming = false
    var failed = false
    /// In a conversation shared to build together, who wrote this (nil for you and for Olo).
    var author: String?
}

/// The iPhone app's state: the session, the conversation on screen and the switches under the
/// composer. Everything that talks to helius-olo.io goes through OloKit, as on the Mac.
@MainActor
final class AppModel: ObservableObject {
    @Published var items: [ChatItem] = []
    @Published var conversations: [Conversation] = []
    @Published var conversationId: Int?
    @Published var sending = false
    @Published var mood: OloMood = .idle
    /// The signed-in email, or nil for an anonymous workspace.
    @Published var email: String?
    @Published var banner: String?
    @Published var showSignIn = false
    /// What the account may do now (the plan and what is left of it), once the server has said.
    @Published var entitlement: Entitlement?
    @Published var showPlans = false
    /// Files waiting to go with the next question.
    @Published var attachments: [Attachment] = []
    /// The project questions are asked in, if any: its instructions and files go with each one.
    @Published var activeProject: Project?
    /// Counts up when the browser returns from a connector's consent page (olo://connected).
    @Published var connectorReturns = 0

    // The switches under the composer, as on the Mac and the web.
    /// "auto" (the default: Olo picks Swift, Standard or Deep for each question), or the depth the person chose.
    @Published var tier: String = AppModel.savedTier() { didSet { UserDefaults.standard.set(tier, forKey: "olo.tier") } }

    /// Auto arrived on 11 December 2026; everyone starts on it once, then their own choice is kept.
    static func savedTier() -> String {
        let d = UserDefaults.standard
        if !d.bool(forKey: "olo.tierAutoIntroduced") {
            d.set(true, forKey: "olo.tierAutoIntroduced")
            d.set("auto", forKey: "olo.tier")
            return "auto"
        }
        return d.string(forKey: "olo.tier") ?? "auto"
    }
    @Published var grounded: Bool = UserDefaults.standard.bool(forKey: "olo.sources") { didSet { UserDefaults.standard.set(grounded, forKey: "olo.sources") } }
    /// "Olo brain": whether questions from this account go to the Olo brain. The same choice as on the web and
    /// the Mac (the account's brainSharing): read from the server, asked once when it was never made, and
    /// saved to the account when the chip or the Settings switch changes it (AppModel+Everyone.swift).
    @Published var brain: Bool = UserDefaults.standard.bool(forKey: "olo.brain") {
        didSet {
            UserDefaults.standard.set(brain, forKey: "olo.brain")
            if !brainFromServer, brain != oldValue { saveBrainChoice(brain) }
        }
    }
    /// Set while the account's choice is being applied, so reading it does not write it back.
    var brainFromServer = false
    /// The one-time question: may Olo add your questions to the Olo brain?
    @Published var showBrainChoice = false
    /// The feature tip on screen, if any (FeatureTips).
    @Published var tip: FeatureTips.Tip?
    @Published var challenge: Bool = UserDefaults.standard.bool(forKey: "olo.challenge") { didSet { UserDefaults.standard.set(challenge, forKey: "olo.challenge") } }
    @Published var isPrivate = false {
        didSet {
            // In a private place Private stays on until the person leaves it (or removes the place).
            if !isPrivate, let place = privatePlace {
                isPrivate = true
                banner = "Private stays on while you are at \(place). Remove the place in Settings, Private places, to change that."
            }
        }
    }
    /// The private place the phone is in, set by PrivatePlaces; while set, Private cannot be turned off.
    @Published var privatePlace: String?
    /// Everyone in the open conversation when it is shared to build together (nil otherwise).
    @Published var people: TogetherPeople?
    /// Conversations other people shared with you.
    @Published var sharedWithMe: [SharedConversation] = []
    /// Set to move to the Olo tab (opening a pair chat from Settings); RootView resets it.
    @Published var showOloTab = false
    var pollTask: Task<Void, Never>?
    /// An invite opened before signing in, accepted once signed in.
    var pendingInvite: JoinInvite?
    /// Counts up when something asks for the Olo tab (joining a shared conversation).
    @Published var chatTabRequests = 0
    @Published var speakAnswers: Bool = UserDefaults.standard.bool(forKey: "olo.speak") { didSet { UserDefaults.standard.set(speakAnswers, forKey: "olo.speak") } }
    @Published var termsAccepted: String = UserDefaults.standard.string(forKey: "olo.termsAccepted") ?? "" { didSet { UserDefaults.standard.set(termsAccepted, forKey: "olo.termsAccepted") } }

    let api: OloAPI
    let purchases = StoreController()
    private var task: Task<Void, Never>?
    var onAnswer: ((String) -> Void)?
    /// The next eight days on this iPhone's calendar and today's reminders, or nil when not allowed or
    /// turned off (set by RootView from CalendarBridge.deviceDay).
    var deviceDay: (@MainActor () -> (events: [PlanEvent], reminders: [String])?)?
    /// Why the calendar did not go with a question about the day (not allowed, or turned off), or nil.
    var dayWithheld: (@MainActor () -> String?)?
    /// Google Calendar through olo-connect (OloKit CalendarConnect), with this session.
    let connect: CalendarConnect
    /// Set by the Connectors screen when Google Calendar is connected and working; a question about the day
    /// asks Google only then, so nobody without Google waits on it.
    static let googleLinkedKey = "olo.googleCalendar"

    init() {
        let api = OloAPI(token: Keychain.read("session"))
        self.api = api
        connect = CalendarConnect(token: { [api] in api.token })
    }

    /// The calendar to send with a question about the asker's own day: this iPhone's and, when connected,
    /// Google's, merged without the same event twice; and a line for each one that could not be read, to
    /// show under the answer. Nothing for any other question.
    func dayAttachment(for text: String) async -> (attachment: Attachment?, notes: [String]) {
        guard DayQuestion.span(text) != nil else { return (nil, []) }
        guard CalendarBridge.inChat else { return (nil, [dayWithheld?() ?? "Your calendar was not sent because Use my calendar is off in Settings."]) }
        let device = deviceDay?()
        var events = device?.events ?? []
        var notes: [String] = []
        var usedGoogle = false
        if UserDefaults.standard.bool(forKey: AppModel.googleLinkedKey), api.token != nil {
            let cal = Calendar.current
            let start = cal.startOfDay(for: Date())
            let end = cal.date(byAdding: .day, value: 8, to: start) ?? Date()
            let connect = self.connect
            // At most four seconds: a slow Google must not hold up the answer.
            let google = await AppModel.within(4) { try await connect.events(from: start, to: end) }
            switch google {
            case .some(let g) where g.brokenReason != nil:
                notes.append("Google Calendar was not read: \(g.brokenReason ?? ""). Reconnect it in Settings, Connectors.")
            case .some(let g) where g.connected:
                events = DayPlan.merge(events, g.events)
                usedGoogle = true
            case .some:
                UserDefaults.standard.set(false, forKey: AppModel.googleLinkedKey)
            case .none:
                notes.append("Google Calendar could not be read just now, so only this iPhone's calendar was used.")
            }
        }
        if device == nil, !usedGoogle, let why = dayWithheld?() { notes.append(why) }
        guard device != nil || usedGoogle else { return (nil, notes) }
        return (DayPlan.attachment(for: text, now: Date(), events: events, reminders: device?.reminders ?? []), notes)
    }

    /// The value of `work`, or nil if it failed or took longer than `seconds`.
    static func within<T: Sendable>(_ seconds: Double, _ work: @escaping @Sendable () async throws -> T) async -> T? {
        await withTaskGroup(of: T?.self) { group in
            group.addTask { try? await work() }
            group.addTask { try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000)); return nil }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
    }

    var needsTerms: Bool { termsAccepted != Legal.termsVersion }
    var signedIn: Bool { email != nil }

    // MARK: Session

    /// A session to ask with: the saved one, or a new anonymous workspace with the free allowance.
    func ensureSession() async throws {
        if api.token != nil { return }
        let s = try await api.createSession()
        api.token = s.token
        Keychain.write("session", s.token)
        email = s.user.email
    }

    func refreshProfile() async {
        guard api.token != nil else { return }
        if let p = try? await api.profile() { email = p.email }
        await syncBrainChoice()
    }

    func requestCode(_ email: String) async -> String? {
        do { try await api.requestEmailCode(email); return nil } catch { return error.localizedDescription }
    }

    func verify(email: String, code: String) async -> String? {
        do {
            let s = try await api.verifyEmailCode(email: email, code: code)
            api.token = s.token
            Keychain.write("session", s.token)
            self.email = s.user.email ?? email
            showSignIn = false
            await loadConversations()
            await syncBrainChoice()
            await refreshEntitlement()
            await acceptPendingInvite()
            return nil
        } catch { return error.localizedDescription }
    }

    func signOut() {
        task?.cancel()
        api.token = nil
        Keychain.write("session", nil)
        email = nil; items = []; conversations = []; conversationId = nil
        entitlement = nil; activeProject = nil; attachments = []
        people = nil; sharedWithMe = []; stopPolling()
    }

    // MARK: Conversations

    func loadConversations() async {
        guard api.token != nil else { return }
        if let list = try? await api.listConversations() { conversations = list }
    }

    func open(_ c: Conversation) async {
        task?.cancel(); sending = false
        conversationId = c.id; isPrivate = false
        guard let messages = try? await api.messages(conversationId: c.id) else { banner = "That conversation could not be loaded."; return }
        items = messages.map { m in
            ChatItem(role: m.role == "user" ? "user" : "assistant", text: m.content, verification: m.verification, sources: m.sources ?? [], author: m.author)
        }
        await refreshPeople()
    }

    func newConversation() {
        task?.cancel(); sending = false
        conversationId = nil; items = []; mood = .idle
        people = nil
    }

    // MARK: Asking

    func stop() {
        task?.cancel()
        sending = false; mood = .idle
        if let i = items.indices.last, items[i].streaming { items[i].streaming = false; items[i].status = nil }
    }

    /// The content to send for a spoken question (Quick Ask, Talk to Olo, Hey Olo): the question, with the
    /// calendar on this iPhone in front of it when it is about the asker's own day, and the calendar's
    /// name so the screen can say it was used.
    func spokenContent(_ text: String) async -> (content: String, calendar: String?) {
        guard let day = await dayAttachment(for: text).attachment else { return (text, nil) }
        recordCalendarShare(text)
        return (MessageComposer.compose(question: text, attachments: [day]).content, day.name)
    }

    /// Sends a question and streams the answer as it is written and checked. A question about your own
    /// day carries the calendar on this iPhone unless `shareCalendar` is false (Plan my day has already
    /// put the day in the question, after showing it).
    func ask(_ raw: String, shareCalendar: Bool = true) {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let files = attachments
        guard !(text.isEmpty && files.isEmpty), !sending else { return }
        banner = nil
        attachments = []
        let project = activeProject?.id
        // A private chat keeps nothing on the server, so its earlier turns go with the question as `history`
        // (read for this answer only, never stored), and a follow-up is understood in context.
        let earlier = isPrivate
            ? PrivateContext.history(earlier: items.filter { !$0.failed && !$0.streaming }.map { (role: $0.role, text: $0.text) })
            : nil
        items.append(ChatItem(role: "user", text: text.isEmpty ? "Explain this." : text, attached: files.map(\.name)))
        let userIndex = items.count - 1
        items.append(ChatItem(role: "assistant", text: "", status: shareCalendar && DayQuestion.span(text) != nil ? "Reading your calendar" : "Thinking", streaming: true))
        let index = items.count - 1
        sending = true; mood = .thinking
        let privateNow = isPrivate

        task = Task { [weak self] in
            guard let self else { return }
            var outcome = StreamOutcome()
            // A question about your own day carries the calendar (this iPhone's and Google's); the question
            // then names it, and anything that could not be read is said under the answer.
            var sent = files
            var calendarNote: [String] = []
            if shareCalendar {
                let day = await self.dayAttachment(for: text)
                calendarNote = day.notes
                if let a = day.attachment {
                    sent.append(a)
                    self.recordCalendarShare(text)
                    if self.items.indices.contains(userIndex) { self.items[userIndex].attached.append(a.name) }
                }
                if self.items.indices.contains(index) { self.items[index].status = "Thinking"; self.items[index].notices = calendarNote }
            }
            let composed = MessageComposer.compose(question: text, attachments: sent)
            if !composed.trimmed.isEmpty { self.banner = "Too long to send whole, so the end was left out: " + composed.trimmed.joined(separator: ", ") + "." }
            do {
                try await self.ensureSession()
                var input = OloAPI.AskInput(conversationId: privateNow ? nil : self.conversationId, content: composed.content, grounded: self.grounded,
                                            projectId: project, challenge: self.challenge, brain: self.brain, isPrivate: privateNow)
                // Auto lets helius-olo.io choose the depth for this question; a depth the person picked is kept.
                input.tier = self.tier == "auto" ? "medium" : self.tier
                input.autoTier = self.tier == "auto"
                input.client = "ios"
                input.history = earlier
                for try await event in self.api.ask(input) {
                    if Task.isCancelled { break }
                    outcome.apply(event)
                    guard self.items.indices.contains(index) else { break }
                    self.items[index].text = outcome.text
                    self.items[index].status = outcome.completed ? nil : outcome.status
                    self.items[index].verification = outcome.verification
                    self.items[index].sources = outcome.sources
                    self.items[index].followUps = outcome.followUps
                    self.items[index].notices = calendarNote + outcome.notices
                    self.items[index].artifacts = outcome.artifacts
                    if case .truncated(let jobId, _) = event, let jobId { self.items[index].buildJobId = jobId }
                    if case .error(let message, _, _) = event { self.items[index].failed = true; self.banner = message }
                }
                if !privateNow, let id = outcome.conversationId { self.conversationId = id }
            } catch let failure as OloAPI.StreamFailure {
                if failure.isQuota {
                    self.banner = self.signedIn ? failure.message : "You have used today's free questions. Sign in to carry on."
                    self.showSignIn = !self.signedIn
                    if self.signedIn {
                        await self.refreshEntitlement()
                        if self.entitlement?.isFree ?? true { self.showPlans = true }
                    }
                } else if failure.isUnauthorized {
                    self.api.token = nil; Keychain.write("session", nil); self.email = nil
                    self.banner = "Your session ended. Ask again to start a new one."
                } else {
                    self.banner = failure.message
                }
                if self.items.indices.contains(index) { self.items[index].failed = true }
            } catch is CancellationError {
                // stopped by the person
            } catch {
                self.banner = OloAPI.isTransientNetworkError(error) ? "Olo could not be reached. Check your connection and ask again." : error.localizedDescription
                if self.items.indices.contains(index) { self.items[index].failed = true }
            }
            guard self.items.indices.contains(index) else { return }
            self.items[index].streaming = false
            self.items[index].status = nil
            if self.items[index].text.isEmpty && self.items[index].failed { self.items.remove(at: index) }
            self.sending = false
            let flagged = outcome.verification?.flaggedCount ?? 0
            self.mood = outcome.text.isEmpty ? .idle : (flagged > 0 ? .unsure : .happy)
            if !outcome.text.isEmpty {
                self.onAnswer?(outcome.text)
                self.answerArrived()
                // The names in the answer help the recogniser hear them next time (never from a private chat).
                if !privateNow { RecognitionHints.remember(from: outcome.text) }
            }
            try? await Task.sleep(nanoseconds: 2_500_000_000)
            if !self.sending { self.mood = .idle }
            if !privateNow { await self.loadConversations(); await self.refreshPeople() }
        }
    }
}

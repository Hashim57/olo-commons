import Foundation

/// The helius-olo.io API: the same account, conversations and answers as the web
/// and iPhone apps. Every answer is written and checked in the cloud (Anthropic,
/// then OpenAI, then open models on Cloudflare; Zeus checks each sentence); the
/// Mac only sends the question and shows the stream.
public final class OloAPI: @unchecked Sendable {
    public static let defaultBase = URL(string: "https://helius-olo.io")!

    public let base: URL
    /// Shared by the extensions in the other files of OloKit (streams for fixes, jobs).
    let session: URLSession
    /// For the answer stream only. The shared session gives a whole transfer 180 seconds, which a
    /// long answer or a live build outran: URLSession then cut the connection and the app saw
    /// "the network connection was lost" mid-answer. A stream may run 20 minutes, with up to
    /// 3 minutes between bytes while a model thinks.
    let streamSession: URLSession
    private let tokenLock = NSLock()
    private var _token: String?

    public init(base: URL = OloAPI.defaultBase, token: String? = nil, session: URLSession? = nil) {
        self.base = base
        self._token = token
        if let session {
            self.session = session
            self.streamSession = session
        } else {
            let cfg = URLSessionConfiguration.default
            cfg.waitsForConnectivity = false
            cfg.timeoutIntervalForRequest = 30
            cfg.timeoutIntervalForResource = 180
            cfg.httpAdditionalHeaders = ["User-Agent": "Olo-macOS/1.0"]
            self.session = URLSession(configuration: cfg)
            let stream = URLSessionConfiguration.default
            stream.waitsForConnectivity = true
            stream.timeoutIntervalForRequest = 180
            stream.timeoutIntervalForResource = 1200
            stream.httpAdditionalHeaders = ["User-Agent": "Olo-macOS/1.0"]
            self.streamSession = URLSession(configuration: stream)
        }
    }

    /// True for the errors a dropped or stalled connection produces, which are worth one quiet
    /// retry before giving up on helius-olo.io: the connection was lost, it timed out, or the
    /// host was briefly unreachable. Not for a server answer (a 4xx or 5xx) or a cancellation.
    public static func isTransientNetworkError(_ error: Error) -> Bool {
        guard let u = error as? URLError else {
            let ns = error as NSError
            return ns.domain == NSURLErrorDomain && [NSURLErrorNetworkConnectionLost, NSURLErrorTimedOut, NSURLErrorCannotConnectToHost, NSURLErrorNotConnectedToInternet].contains(ns.code)
        }
        switch u.code {
        case .networkConnectionLost, .timedOut, .cannotConnectToHost, .notConnectedToInternet, .cannotFindHost, .dnsLookupFailed, .secureConnectionFailed: return true
        default: return false
        }
    }

    public var token: String? {
        get { tokenLock.lock(); defer { tokenLock.unlock() }; return _token }
        set { tokenLock.lock(); _token = newValue; tokenLock.unlock() }
    }

    // MARK: tRPC helpers

    func run<T: Decodable>(_ req: URLRequest, as: T.Type) async throws -> T {
        let (data, resp) = try await session.data(for: req)
        let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
        return try TRPC.decode(T.self, data: data, status: status)
    }

    // MARK: Account

    /// A new anonymous workspace with the free allowance ("Start using Olo" on the web).
    public func createSession() async throws -> SessionResult {
        let req = try TRPC.mutationRequest(base: base, path: "auth.createSession", input: NoInput(), token: nil)
        return try await run(req, as: SessionResult.self)
    }

    public struct EmailInput: Codable { let email: String }
    public struct CodeInput: Codable { let email: String; let code: String }

    /// Sends a six digit sign-in code to the address.
    public func requestEmailCode(_ email: String) async throws {
        let req = try TRPC.mutationRequest(base: base, path: "auth.requestEmailCode", input: EmailInput(email: email), token: token)
        _ = try await run(req, as: JSONValue.self)
    }

    /// Verifies the code; the anonymous workspace (if any) moves into the account.
    public func verifyEmailCode(email: String, code: String) async throws -> SessionResult {
        let req = try TRPC.mutationRequest(base: base, path: "auth.verifyEmailCode", input: CodeInput(email: email, code: code), token: token)
        return try await run(req, as: SessionResult.self)
    }

    public struct Profile: Codable, Sendable { public var email: String? }

    public func profile() async throws -> Profile {
        try await run(try TRPC.queryRequest(base: base, path: "auth.profile", token: token), as: Profile.self)
    }

    public struct ConsentInput: Codable, Sendable {
        public let consent: Bool
        public init(consent: Bool) { self.consent = consent }
    }

    /// Records whether this person's conversations may be used to improve Olo and train
    /// Zeus (auth.setTrainingConsent). A server that does not know the procedure yet
    /// answers NOT_FOUND; the caller keeps the choice locally in that case.
    public func setTrainingConsent(_ consent: Bool) async throws {
        let req = try TRPC.mutationRequest(base: base, path: "auth.setTrainingConsent", input: ConsentInput(consent: consent), token: token)
        _ = try await run(req, as: JSONValue.self)
    }

    /// The session user with the account's Olo brain default (auth.me). An older server without
    /// the procedure, or one that leaves the field out, reads as .unknown.
    public func brainSharingState() async throws -> BrainSharingState {
        let value = try await run(try TRPC.queryRequest(base: base, path: "auth.me", token: token), as: JSONValue.self)
        return BrainSharingState.read(value)
    }

    public struct BrainSharingInput: Codable, Sendable {
        public let share: Bool
        public init(share: Bool) { self.share = share }
    }

    struct BrainSharingResult: Codable, Sendable { var brainSharing: Bool? }

    /// Saves the account default for the Olo brain (auth.setBrainSharing). An anonymous workspace
    /// is refused (PRECONDITION_FAILED); the caller keeps the choice on the Mac then.
    @discardableResult
    public func setBrainSharing(_ share: Bool) async throws -> Bool {
        let req = try TRPC.mutationRequest(base: base, path: "auth.setBrainSharing", input: BrainSharingInput(share: share), token: token)
        return try await run(req, as: BrainSharingResult.self).brainSharing ?? share
    }

    // MARK: Conversations

    public func listConversations() async throws -> [Conversation] {
        try await run(try TRPC.queryRequest(base: base, path: "chat.listConversations", token: token), as: [Conversation].self)
    }

    public struct ConversationInput: Codable { let conversationId: Int }

    public func messages(conversationId: Int) async throws -> [Message] {
        let req = try TRPC.queryRequest(base: base, path: "chat.getMessages", input: ConversationInput(conversationId: conversationId), token: token)
        return try await run(req, as: [Message].self)
    }

    // MARK: Asking

    public struct AskInput: Codable, Sendable {
        public var conversationId: Int?
        public var content: String
        public var tier: String = "medium"
        public var grounded: Bool = false
        public var ghost: Bool = false
        public var autoTier: Bool = true
        public var computeMode: Bool = false
        /// Scopes the question to a project: its instructions and files go with it.
        public var projectId: Int?
        /// "Challenge me": Olo disagrees first when the evidence points the other way, with no praise and no softening.
        public var challenge: Bool = false
        /// Redo the last exchange: the previous reply is dropped first.
        public var regenerate: Bool = false
        /// Add this question to the Olo brain once answered (ignored by the server for private chats).
        public var brain: Bool = false
        /// A private chat: nothing stored on the server, no memory, no training, never the brain (sent as "private").
        public var isPrivate: Bool = false
        /// Which client asked.
        public var client: String = "macos"
        /// A spoken question (Talk to Olo, Hey Olo, spoken Quick Ask): helius-olo.io searches the web for it only
        /// when it is about the present or near the person, so the voice starts sooner (olo-web v88). Older
        /// servers ignore it.
        public var voice: Bool = false
        /// A private chat's earlier turns, held by the app because the server keeps nothing. helius-olo.io
        /// (v89 and later) reads them for this answer only and never stores them; older servers ignore them.
        public var history: [HistoryTurn]?
        /// The language Olo works in on this device (OloLanguage: the person's choice, or the device's preferred
        /// language), as a BCP-47 tag. helius-olo.io (v93 and later) answers in the language the message is
        /// written in and uses this only when the message does not show one (a name, a number, "ok");
        /// older servers ignore it.
        public var language: String? = OloLanguage.current()
        /// What the person asked Olo to call them (PersonName), so the answer can use their name where it fits
        /// (helius-olo.io v95 and later; older servers ignore it). Not sent in a private chat.
        public var name: String? = PersonName.stored()
        /// The country in the device's settings, two letters ("GB"), so advice, units, prices and who to call
        /// fit where the person lives (v95 and later; older servers ignore it).
        public var region: String? = Locale.current.region?.identifier

        public struct HistoryTurn: Codable, Equatable, Sendable {
            public var role: String
            public var content: String
            public init(role: String, content: String) { self.role = role; self.content = content }
        }

        enum CodingKeys: String, CodingKey {
            case conversationId, content, tier, grounded, ghost, autoTier, computeMode, projectId, challenge, regenerate, brain, client, voice, history, language, name, region
            case isPrivate = "private"
        }

        public init(conversationId: Int?, content: String, grounded: Bool = false, ghost: Bool = false, projectId: Int? = nil, challenge: Bool = false, regenerate: Bool = false,
                    brain: Bool = false, isPrivate: Bool = false) {
            self.conversationId = conversationId; self.content = content; self.grounded = grounded; self.ghost = ghost || isPrivate
            self.projectId = projectId; self.challenge = challenge; self.regenerate = regenerate
            // A private chat never goes to the brain, whatever the toggle says.
            self.isPrivate = isPrivate
            // Nothing about the person goes with a private chat beyond the question itself.
            if isPrivate || ghost { self.name = nil }
            self.brain = brain && !isPrivate && !ghost
        }
    }

    public struct StreamFailure: Error, LocalizedError, Equatable {
        public var message: String
        public var code: String?
        public var httpStatus: Int
        public init(message: String, code: String?, httpStatus: Int) {
            self.message = message; self.code = code; self.httpStatus = httpStatus
        }
        public var errorDescription: String? { message }
        /// The free allowance is used up: signing in (or a plan) is the way on.
        public var isQuota: Bool { code == "quota_exceeded" || httpStatus == 402 }
        public var isUnauthorized: Bool { httpStatus == 401 }
        /// The service (not the question) failed: worth trying the Commons instead.
        public var isServiceFailure: Bool { httpStatus >= 500 || httpStatus == 0 }
    }

    /// Asks a question and streams the answer as it is written and checked.
    public func ask(_ input: AskInput) -> AsyncThrowingStream<StreamEvent, Error> {
        let session = self.streamSession
        let url = base.appendingPathComponent("api/chat/stream")
        let token = self.token
        return AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    var req = URLRequest(url: url)
                    req.httpMethod = "POST"
                    req.timeoutInterval = 180
                    req.setValue("application/json", forHTTPHeaderField: "Content-Type")
                    req.setValue("application/x-ndjson, application/json", forHTTPHeaderField: "Accept")
                    if let token { req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
                    req.httpBody = try JSONEncoder().encode(input)
                    let (bytes, resp) = try await session.bytes(for: req)
                    let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
                    if !(200..<300).contains(status) {
                        var data = Data()
                        for try await b in bytes { data.append(b); if data.count > 64_000 { break } }
                        let v = try? JSONDecoder().decode(JSONValue.self, from: data)
                        throw StreamFailure(message: v?["message"]?.stringValue ?? "helius-olo.io answered \(status).",
                                            code: v?["code"]?.stringValue, httpStatus: status)
                    }
                    for try await line in bytes.lines {
                        if let event = StreamEvent.parse(line: line) { continuation.yield(event) }
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}

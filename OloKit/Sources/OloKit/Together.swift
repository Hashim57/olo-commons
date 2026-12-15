import Foundation

// Circles (a Growth plan's allowance shared with up to four people), building together (a conversation
// shared with friends or colleagues) and the Helius Foundation pledge (11 December 2026). The server side is
// helius-olo.io v92: server/circles.ts, server/together.ts, server/foundation.ts.

public struct CircleMember: Codable, Equatable, Identifiable, Sendable {
    /// Filled in only for the owner of the circle (so they can remove someone); empty for members.
    public var userId: String
    public var email: String?
    public var joinedAt: String
    public var messagesLast30Days: Int
    public var isYou: Bool
    public var id: String { userId.isEmpty ? (email ?? joinedAt) : userId }

    public init(userId: String, email: String?, joinedAt: String = "", messagesLast30Days: Int = 0, isYou: Bool = false) {
        self.userId = userId; self.email = email; self.joinedAt = joinedAt; self.messagesLast30Days = messagesLast30Days; self.isYou = isYou
    }

    enum CodingKeys: String, CodingKey { case userId, email, joinedAt, messagesLast30Days, isYou }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        userId = (try? c.decode(String.self, forKey: .userId)) ?? ""
        email = try? c.decodeIfPresent(String.self, forKey: .email)
        joinedAt = (try? c.decode(String.self, forKey: .joinedAt)) ?? ""
        messagesLast30Days = (try? c.decode(Int.self, forKey: .messagesLast30Days)) ?? 0
        isYou = (try? c.decode(Bool.self, forKey: .isYou)) ?? false
    }

    /// The owner is listed first; the first part of the email is shown.
    public var label: String { isYou ? "You" : (email ?? "Someone") }
}

public struct CircleSummary: Codable, Equatable, Sendable {
    public var id: String
    public var name: String
    /// "owner" or "member".
    public var role: String
    public var ownerEmail: String?
    public var members: [CircleMember]
    public var maxMembers: Int

    public init(id: String, name: String, role: String, ownerEmail: String? = nil, members: [CircleMember] = [], maxMembers: Int = 4) {
        self.id = id; self.name = name; self.role = role; self.ownerEmail = ownerEmail; self.members = members; self.maxMembers = maxMembers
    }

    public var isOwner: Bool { role == "owner" }
    /// People other than the owner.
    public var others: Int { max(0, members.count - 1) }
    public var full: Bool { others >= maxMembers }
}

public struct CircleInfo: Codable, Equatable, Sendable {
    public var available: Bool
    /// True when this person pays for Growth (or Enterprise) and so can start a circle.
    public var canCreate: Bool
    public var circle: CircleSummary?
    public var messageLimit: Int?
    public var messagesRemaining: Int?

    public init(available: Bool = true, canCreate: Bool = false, circle: CircleSummary? = nil, messageLimit: Int? = nil, messagesRemaining: Int? = nil) {
        self.available = available; self.canCreate = canCreate; self.circle = circle; self.messageLimit = messageLimit; self.messagesRemaining = messagesRemaining
    }

    enum CodingKeys: String, CodingKey { case available, canCreate, circle, messageLimit, messagesRemaining }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        available = (try? c.decode(Bool.self, forKey: .available)) ?? true
        canCreate = (try? c.decode(Bool.self, forKey: .canCreate)) ?? false
        circle = try? c.decodeIfPresent(CircleSummary.self, forKey: .circle)
        messageLimit = try? c.decodeIfPresent(Int.self, forKey: .messageLimit)
        messagesRemaining = try? c.decodeIfPresent(Int.self, forKey: .messagesRemaining)
    }

    /// "4,210 of 5,000 messages left this period, shared by 3 people."
    public var allowanceLine: String? {
        guard let limit = messageLimit, let left = messagesRemaining else { return nil }
        let f = NumberFormatter(); f.numberStyle = .decimal; f.locale = Locale(identifier: "en_GB")
        let people = circle?.members.count ?? 1
        let shared = people > 1 ? ", shared by \(people) people" : ""
        return "\(f.string(from: NSNumber(value: left)) ?? "\(left)") of \(f.string(from: NSNumber(value: limit)) ?? "\(limit)") messages left this period\(shared)."
    }
}

public struct InviteLink: Codable, Equatable, Sendable {
    public var code: String
    public var link: String
    public var expiresAt: String
    public init(code: String, link: String, expiresAt: String) { self.code = code; self.link = link; self.expiresAt = expiresAt }

    /// The message sent with the share sheet.
    public func message(circle: Bool) -> String {
        circle
            ? "Join my Olo circle and use my Growth plan: \(link)\nOr enter this code in Olo, Settings, Share your plan: \(code)"
            : "Build with me in Olo: \(link)\nOr enter this code in Olo, Settings, Join a conversation: \(code)"
    }
}

public struct SharedConversation: Codable, Equatable, Identifiable, Sendable {
    public var id: Int
    public var title: String
    public var ownerLabel: String
    public var joinedAt: String
    public var updatedAt: String
    public init(id: Int, title: String, ownerLabel: String, joinedAt: String = "", updatedAt: String = "") {
        self.id = id; self.title = title; self.ownerLabel = ownerLabel; self.joinedAt = joinedAt; self.updatedAt = updatedAt
    }
}

public struct TogetherPerson: Codable, Equatable, Identifiable, Sendable {
    public var label: String
    public var owner: Bool
    public var isYou: Bool
    /// Filled in only for the owner of the conversation (so they can remove someone).
    public var userId: String
    public var id: String { userId.isEmpty ? label : userId }
    public init(label: String, owner: Bool, isYou: Bool, userId: String = "") { self.label = label; self.owner = owner; self.isYou = isYou; self.userId = userId }
}

public struct TogetherPeople: Codable, Equatable, Sendable {
    /// True when the person asking started the conversation.
    public var owner: Bool
    public var people: [TogetherPerson]
    public init(owner: Bool, people: [TogetherPerson]) { self.owner = owner; self.people = people }
    public var shared: Bool { people.count > 1 }
}

public struct JoinedConversation: Codable, Equatable, Sendable {
    public var conversationId: Int
    public var title: String
}

public struct LedgerAllocation: Codable, Equatable, Sendable {
    public var cause: String
    public var amount: Double
    public var partner: String?
    public var note: String?
}

public struct LedgerMonth: Codable, Equatable, Sendable {
    public var month: String
    public var revenueReceived: Double
    public var pledged: Double
    public var currency: String
    public var allocations: [LedgerAllocation]
    public var note: String?
}

public struct FoundationLedger: Codable, Equatable, Sendable {
    public var statement: String
    public var months: [LedgerMonth]
    public var totalPledged: Double
    public var currency: String?
}

/// The pledge as the apps say it, and where the figures are.
public enum FoundationPledge {
    public static let line = "10% of what Helius receives from your plan is pledged to the Helius Foundation, for trees, clean water, research and a clean energy future."
    public static let detail = "The pledge comes out of what Helius receives after the App Store's fee, not on top of your price, and it is not a donation by you. The Helius Foundation is being set up and registered; each month's figures are published once final."
    public static let url = URL(string: "https://helius-olo.io/impact")!
}

/// An invite from a link or a typed code: olo://join?circle=CODE, https://helius-olo.io/join?together=CODE, or the code alone.
public enum JoinInvite: Equatable, Sendable {
    case circle(String)
    case together(String)

    public static func parse(_ url: URL) -> JoinInvite? {
        let host = url.host?.lowercased() ?? ""
        let isApp = url.scheme == "olo" && host == "join"
        let isWeb = (url.scheme == "https") && (host == "helius-olo.io" || host == "www.helius-olo.io") && url.path == "/join"
        guard isApp || isWeb, let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems else { return nil }
        if let c = items.first(where: { $0.name == "circle" })?.value.flatMap(clean) { return .circle(c) }
        if let t = items.first(where: { $0.name == "together" })?.value.flatMap(clean) { return .together(t) }
        return nil
    }

    /// A code typed or pasted: the link itself, or just the code.
    public static func code(from text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let url = URL(string: trimmed), url.scheme != nil, let invite = parse(url) {
            switch invite { case .circle(let c), .together(let c): return c }
        }
        return clean(trimmed)
    }

    static func clean(_ raw: String) -> String? {
        let code = String(raw.filter { $0.isLetter || $0.isNumber }.prefix(64))
        return code.count >= 8 && code.allSatisfy({ $0.isASCII }) ? code : nil
    }
}

// MARK: Server calls

extension OloAPI {
    public struct InviteCodeInput: Codable, Sendable { public let code: String; public init(code: String) { self.code = code } }
    public struct NameInput: Codable, Sendable { public let name: String; public init(name: String) { self.name = name } }
    public struct UserInput: Codable, Sendable { public let userId: String; public init(userId: String) { self.userId = userId } }
    public struct ConversationMemberInput: Codable, Sendable {
        public let conversationId: Int
        public let userId: String
        public init(conversationId: Int, userId: String) { self.conversationId = conversationId; self.userId = userId }
    }

    // Circles

    public func circleMine() async throws -> CircleInfo {
        try await run(try TRPC.queryRequest(base: base, path: "circle.mine", token: token), as: CircleInfo.self)
    }

    public func circleCreate(name: String = "My circle") async throws {
        _ = try await run(try TRPC.mutationRequest(base: base, path: "circle.create", input: NameInput(name: name), token: token), as: JSONValue.self)
    }

    public func circleInvite() async throws -> InviteLink {
        try await run(try TRPC.mutationRequest(base: base, path: "circle.invite", token: token), as: InviteLink.self)
    }

    public func circleAccept(code: String) async throws {
        _ = try await run(try TRPC.mutationRequest(base: base, path: "circle.accept", input: InviteCodeInput(code: code), token: token), as: JSONValue.self)
    }

    public func circleLeave() async throws {
        _ = try await run(try TRPC.mutationRequest(base: base, path: "circle.leave", token: token), as: JSONValue.self)
    }

    public func circleRemove(userId: String) async throws {
        _ = try await run(try TRPC.mutationRequest(base: base, path: "circle.remove", input: UserInput(userId: userId), token: token), as: JSONValue.self)
    }

    public func circleClose() async throws {
        _ = try await run(try TRPC.mutationRequest(base: base, path: "circle.close", token: token), as: JSONValue.self)
    }

    // Building together

    public func togetherInvite(conversationId: Int) async throws -> InviteLink {
        try await run(try TRPC.mutationRequest(base: base, path: "together.invite", input: ConversationInput(conversationId: conversationId), token: token), as: InviteLink.self)
    }

    public func togetherAccept(code: String) async throws -> JoinedConversation {
        try await run(try TRPC.mutationRequest(base: base, path: "together.accept", input: InviteCodeInput(code: code), token: token), as: JoinedConversation.self)
    }

    public func togetherPeople(conversationId: Int) async throws -> TogetherPeople {
        try await run(try TRPC.queryRequest(base: base, path: "together.people", input: ConversationInput(conversationId: conversationId), token: token), as: TogetherPeople.self)
    }

    public func sharedConversations() async throws -> [SharedConversation] {
        try await run(try TRPC.queryRequest(base: base, path: "together.shared", token: token), as: [SharedConversation].self)
    }

    public func togetherLeave(conversationId: Int) async throws {
        _ = try await run(try TRPC.mutationRequest(base: base, path: "together.leave", input: ConversationInput(conversationId: conversationId), token: token), as: JSONValue.self)
    }

    public func togetherRemove(conversationId: Int, userId: String) async throws {
        _ = try await run(try TRPC.mutationRequest(base: base, path: "together.remove", input: ConversationMemberInput(conversationId: conversationId, userId: userId), token: token), as: JSONValue.self)
    }

    // The pledge

    public func foundationLedger() async throws -> FoundationLedger {
        try await run(try TRPC.queryRequest(base: base, path: "foundation.ledger", token: token), as: FoundationLedger.self)
    }
}

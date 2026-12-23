import Foundation

// Three things from 23 December 2026, shared by the iPhone and the Mac:
// - Olo organises the library (olo-web server/organise.ts): chat.organise and chat.undoOrganise.
// - Tasks for your Mac (server/deviceTasks.ts): the phone sends, the Mac collects, asks, does and reports.
// - Olo pair mode (server/pairs.ts): two accounts linked, a pair chat, a shared project, shared memory.

// MARK: - Organising

public struct OrganiseMove: Codable, Equatable, Sendable {
    public var conversationId: Int
    public var title: String
    public var toFolder: String?
    public var toProjectId: Int?
    public var toProjectName: String?
    public var reason: String
}

public struct OrganiseResult: Codable, Equatable, Sendable {
    public var batchId: String?
    public var moves: [OrganiseMove]

    /// "Olo filed 12 conversations into Work, Code and Travel."
    public var summary: String {
        guard !moves.isEmpty else { return "Everything is already in its place." }
        var places: [String] = []
        for m in moves { if let p = m.toProjectName ?? m.toFolder, !places.contains(p) { places.append(p) } }
        let shown = places.prefix(3)
        let list = shown.count <= 1 ? (shown.first ?? "") : shown.dropLast().joined(separator: ", ") + " and " + shown.last!
        return "Olo filed \(moves.count) conversation\(moves.count == 1 ? "" : "s")\(list.isEmpty ? "" : " into \(list)")."
    }
}

// MARK: - Tasks for your Mac

public struct DeviceTask: Codable, Equatable, Identifiable, Sendable {
    public enum Kind: String, Codable, CaseIterable, Sendable { case find, summarise, ask, write, open }
    public var id: Int
    public var kind: Kind
    public var request: String
    /// queued, waiting, running, done, declined, failed
    public var state: String
    public var result: String?
    public var device: String?
    public var createdAt: String
    public var updatedAt: String
    public var description: String

    public var isOpen: Bool { state == "queued" || state == "waiting" || state == "running" }

    public var stateLine: String {
        switch state {
        case "queued": return "Waiting for your Mac to pick it up"
        case "waiting": return "Waiting for you to press Allow on the Mac"
        case "running": return "Working on it"
        case "done": return "Done"
        case "declined": return "Declined on the Mac"
        default: return "Could not be done"
        }
    }
}

extension DeviceTask.Kind {
    public var label: String {
        switch self {
        case .find: return "Find files"
        case .summarise: return "Summarise a file"
        case .ask: return "Ask about my files"
        case .write: return "Write a document"
        case .open: return "Open a web page"
        }
    }
    public var hint: String {
        switch self {
        case .find: return "tax return 2025"
        case .summarise: return "Contract.pdf"
        case .ask: return "When does my car insurance renew?"
        case .write: return "A thank you letter to Sarah for the flowers"
        case .open: return "https://helius-olo.io"
        }
    }
    public var symbol: String {
        switch self {
        case .find: return "magnifyingglass"
        case .summarise: return "doc.text.magnifyingglass"
        case .ask: return "questionmark.folder"
        case .write: return "square.and.pencil"
        case .open: return "safari"
        }
    }
}

/// The Mac's side of a task, kept pure so it is tested: which files match, and the question for Olo.
public enum MacTaskWork {
    static let stop: Set<String> = ["the", "and", "for", "with", "from", "that", "this", "what", "when", "where", "which", "does", "my", "about", "into", "your", "have", "file", "files"]

    public static func terms(_ text: String) -> [String] {
        text.lowercased().folding(options: .diacriticInsensitive, locale: nil)
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { $0.count >= 3 && !stop.contains($0) }
    }

    /// How well a file matches: each term in the name counts 3, each in the text counts 1.
    public static func score(name: String, text: String?, terms: [String]) -> Int {
        let n = name.lowercased(), t = (text ?? "").lowercased()
        return terms.reduce(0) { $0 + (n.contains($1) ? 3 : 0) + (t.contains($1) ? 1 : 0) }
    }

    /// Only web addresses open on the Mac.
    public static func safeURL(_ s: String) -> URL? {
        guard let u = URL(string: s.trimmingCharacters(in: .whitespacesAndNewlines)), let scheme = u.scheme?.lowercased(),
              scheme == "https" || scheme == "http", u.host != nil else { return nil }
        return u
    }

    public static func summarisePrompt(name: String, text: String) -> String {
        "Summarise this file for me in a few short paragraphs, then list anything I need to act on, with dates.\n\nFile: \(name)\n\n\(text)"
    }

    public static func askPrompt(question: String, files: [(name: String, text: String)]) -> String {
        let body = files.map { "File: \($0.name)\n\($0.text)" }.joined(separator: "\n\n---\n\n")
        return "Answer my question from these files on my Mac. Say which file each part of the answer comes from, and say so if the files do not answer it.\n\nQuestion: \(question)\n\n\(body)"
    }

    public static func writePrompt(_ request: String) -> String {
        "Write this document for me, ready to use, in plain text with headings where they help. No preamble.\n\n\(request)"
    }

    /// A safe file name for a written document: "A thank you letter to Sarah.md".
    public static func fileName(for request: String) -> String {
        let cleaned = request.components(separatedBy: CharacterSet.alphanumerics.union(.whitespaces).inverted).joined()
            .split(separator: " ").prefix(10).joined(separator: " ")
        return (cleaned.isEmpty ? "Olo document" : cleaned) + ".md"
    }
}

// MARK: - Pair mode

public struct OloPair: Codable, Equatable, Identifiable, Sendable {
    public var id: Int
    public var partnerName: String
    public var myName: String
    public var iShare: Bool
    public var theyShare: Bool
    public var projectId: Int?
    public var conversationId: Int?
    public var createdAt: String
}

public struct PairCode: Codable, Equatable, Sendable {
    public var code: String
    public var expiresAt: String
}

public struct PairMemory: Codable, Equatable, Identifiable, Sendable {
    public var id: Int
    public var content: String
    public var byMe: Bool
    public var createdAt: String
}

// MARK: - The calls

extension OloAPI {
    struct OrganiseInput: Encodable { let preview: Bool }
    struct BatchInput: Encodable { let batchId: String }
    struct Restored: Decodable { let restored: Int }
    struct TaskInput: Encodable { let kind: String; let request: String }
    struct CollectInput: Encodable { let device: String }
    struct ReportInput: Encodable { let id: Int; let state: String; let result: String? }
    struct TaskId: Encodable { let id: Int }
    struct AcceptInput: Encodable { let code: String; let name: String }
    struct PairId: Encodable { let pairId: Int }
    struct SharingInput: Encodable { let pairId: Int; let share: Bool }
    struct RememberInput: Encodable { let pairId: Int; let content: String }
    struct ForgetInput: Encodable { let pairId: Int; let memoryId: Int }
    struct Ok: Decodable { let ok: Bool }

    public func organise(preview: Bool = false) async throws -> OrganiseResult {
        try await run(try TRPC.mutationRequest(base: base, path: "chat.organise", input: OrganiseInput(preview: preview), token: token), as: OrganiseResult.self)
    }

    public func undoOrganise(_ batchId: String) async throws -> Int {
        try await run(try TRPC.mutationRequest(base: base, path: "chat.undoOrganise", input: BatchInput(batchId: batchId), token: token), as: Restored.self).restored
    }

    public func sendTask(_ kind: DeviceTask.Kind, _ request: String) async throws -> DeviceTask {
        try await run(try TRPC.mutationRequest(base: base, path: "devices.sendTask", input: TaskInput(kind: kind.rawValue, request: request), token: token), as: DeviceTask.self)
    }

    public func tasks() async throws -> [DeviceTask] {
        try await run(try TRPC.queryRequest(base: base, path: "devices.tasks", token: token), as: [DeviceTask].self)
    }

    public func collectTasks(device: String) async throws -> [DeviceTask] {
        try await run(try TRPC.mutationRequest(base: base, path: "devices.collect", input: CollectInput(device: device), token: token), as: [DeviceTask].self)
    }

    public func reportTask(_ id: Int, state: String, result: String? = nil) async throws {
        _ = try await run(try TRPC.mutationRequest(base: base, path: "devices.report", input: ReportInput(id: id, state: state, result: result), token: token), as: Ok.self)
    }

    public func cancelTask(_ id: Int) async throws {
        _ = try await run(try TRPC.mutationRequest(base: base, path: "devices.cancel", input: TaskId(id: id), token: token), as: Ok.self)
    }

    public func pairInvite(name: String) async throws -> PairCode {
        try await run(try TRPC.mutationRequest(base: base, path: "pair.invite", input: OloAPI.NameInput(name: name), token: token), as: PairCode.self)
    }

    public func pairAccept(code: String, name: String) async throws -> OloPair {
        try await run(try TRPC.mutationRequest(base: base, path: "pair.accept", input: AcceptInput(code: code, name: name), token: token), as: OloPair.self)
    }

    public func pairs() async throws -> [OloPair] {
        try await run(try TRPC.queryRequest(base: base, path: "pair.list", token: token), as: [OloPair].self)
    }

    public func pairSharing(_ pairId: Int, share: Bool) async throws {
        _ = try await run(try TRPC.mutationRequest(base: base, path: "pair.setSharing", input: SharingInput(pairId: pairId, share: share), token: token), as: Ok.self)
    }

    public func unpair(_ pairId: Int) async throws {
        _ = try await run(try TRPC.mutationRequest(base: base, path: "pair.unpair", input: PairId(pairId: pairId), token: token), as: Ok.self)
    }

    public func pairMemories(_ pairId: Int) async throws -> [PairMemory] {
        try await run(try TRPC.queryRequest(base: base, path: "pair.memories", input: PairId(pairId: pairId), token: token), as: [PairMemory].self)
    }

    public func pairRemember(_ pairId: Int, _ content: String) async throws {
        _ = try await run(try TRPC.mutationRequest(base: base, path: "pair.remember", input: RememberInput(pairId: pairId, content: content), token: token), as: Ok.self)
    }

    public func pairForget(_ pairId: Int, memoryId: Int) async throws {
        _ = try await run(try TRPC.mutationRequest(base: base, path: "pair.forget", input: ForgetInput(pairId: pairId, memoryId: memoryId), token: token), as: Ok.self)
    }

    /// A one-off answer from Olo that is not kept as a conversation (ghost), for a Mac task.
    public func answerOnce(_ prompt: String) async throws -> String {
        var input = AskInput(conversationId: nil, content: prompt)
        input.ghost = true
        var text = ""
        for try await event in ask(input) {
            switch event {
            case .delta(let d): text += d
            case .error(let message, _, _): throw NSError(domain: "Olo", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
            default: break
            }
        }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

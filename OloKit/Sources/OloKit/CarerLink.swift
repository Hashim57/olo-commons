import CryptoKit
import Foundation

// The carer link (23 December 2026): My Day shared from the person's phone with their carer, through
// helius-olo.io, which relays boxes it cannot open.
//
// The phone makes a secret of two random 32 byte halves: a token (the only thing the server sees, and
// it keeps just its SHA-256) and a key (which never leaves the devices). The invite is
// https://helius-olo.io/carer#v1.<token>.<key>; the part after # is never sent to a server. Each update
// is sealed with AES-256-GCM (nonce first, tag last, base64), the same format as the web's
// lib/carerSeal.ts, and a shared test vector holds the two to it.

public struct CarerSecret: Codable, Equatable, Hashable, Sendable {
    public var token: String
    public var key: String

    public init(token: String, key: String) { self.token = token; self.key = key }

    public static func new() -> CarerSecret {
        CarerSecret(token: b64url(SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) }),
                    key: b64url(SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) }))
    }

    public var fragment: String { "v1.\(token).\(key)" }
    public var inviteURL: URL { URL(string: "https://helius-olo.io/carer#\(fragment)")! }
    public var appURL: URL { URL(string: "olo://carer#\(fragment)")! }

    /// The invite link, the olo:// link, or just "v1.token.key".
    public static func parse(_ text: String) -> CarerSecret? {
        let pattern = #"v1\.([A-Za-z0-9_-]{43})\.([A-Za-z0-9_-]{43})"#
        guard let re = try? NSRegularExpression(pattern: pattern),
              let m = re.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let t = Range(m.range(at: 1), in: text), let k = Range(m.range(at: 2), in: text) else { return nil }
        return CarerSecret(token: String(text[t]), key: String(text[k]))
    }

    static func b64url(_ d: Data) -> String {
        d.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }

    static func bytes(b64url s: String) -> Data? {
        var t = s.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while t.count % 4 != 0 { t += "=" }
        return Data(base64Encoded: t)
    }
}

public enum CarerSeal {
    /// Seals bytes under the key: base64 of nonce, ciphertext and tag.
    public static func seal(_ plain: Data, key: String, nonce: Data? = nil) throws -> String {
        guard let k = CarerSecret.bytes(b64url: key), k.count == 32 else { throw CocoaError(.coderInvalidValue) }
        let n = try nonce.map { try AES.GCM.Nonce(data: $0) } ?? AES.GCM.Nonce()
        let box = try AES.GCM.seal(plain, using: SymmetricKey(data: k), nonce: n)
        guard let combined = box.combined else { throw CocoaError(.coderInvalidValue) }
        return combined.base64EncodedString()
    }

    /// Opens a box; nil when it was not sealed with this key or was changed on the way.
    public static func open(_ box: String, key: String) -> Data? {
        guard let k = CarerSecret.bytes(b64url: key), k.count == 32, let all = Data(base64Encoded: box), all.count >= 28,
              let sealed = try? AES.GCM.SealedBox(combined: all) else { return nil }
        return try? AES.GCM.open(sealed, using: SymmetricKey(data: k))
    }

    public static func seal<T: Encodable>(_ value: T, key: String) throws -> String {
        let e = JSONEncoder()
        e.outputFormatting = [.sortedKeys]
        return try seal(try e.encode(value), key: key)
    }

    public static func open<T: Decodable>(_ box: String, key: String, as: T.Type) -> T? {
        open(box, key: key).flatMap { try? JSONDecoder().decode(T.self, from: $0) }
    }
}

/// What the person's phone shares: the state of the day, as counts, ticks and times. Never the words of
/// a question, the notes, the photos or the address.
public struct CarerState: Codable, Equatable, Sendable {
    public struct Next: Codable, Equatable, Sendable { public var title: String; public var time: String }
    public struct Dose: Codable, Equatable, Sendable {
        public var name: String
        public var time: String
        /// "taken", "due" or "later".
        public var state: String
        public var at: String?
    }
    public var v = 1
    public var name: String
    public var updated: String
    public var now: String?
    public var next: Next?
    public var doses: [Dose]
    public var tasksDone: Int
    public var tasksTotal: Int
    public var questions: Int
    public var topTopic: String?
    public var help: Int
    public var home: Int
    public var scamWarnings: Int

    public static func of(_ p: CareProfile, now: Date, calendar: Calendar = .current) -> CarerState {
        let pos = CareGuide.routinePosition(p, now: now, calendar: calendar)
        let doses = CareGuide.doses(p, now: now, calendar: calendar).map { d -> Dose in
            switch d.state {
            case .taken(let at): return Dose(name: d.medicine.name, time: d.time.shown, state: "taken", at: ClockTime.of(at, calendar: calendar).shown)
            case .due: return Dose(name: d.medicine.name, time: d.time.shown, state: "due", at: nil)
            case .later: return Dose(name: d.medicine.name, time: d.time.shown, state: "later", at: nil)
            }
        }
        let todo = CareGuide.tasks(p, on: now, calendar: calendar)
        let day = p.log[CareGuide.dayKey(now, calendar: calendar)] ?? DayLog()
        let top = day.questions.max { $0.value == $1.value ? $0.key > $1.key : $0.value < $1.value }
        let iso = ISO8601DateFormatter()
        return CarerState(name: p.callName, updated: iso.string(from: now), now: pos.now?.title,
                          next: pos.next.map { Next(title: $0.title, time: $0.time.shown) }, doses: doses,
                          tasksDone: todo.filter { CareGuide.isDone($0, on: now, calendar: calendar) }.count, tasksTotal: todo.count,
                          questions: day.questionCount, topTopic: (top?.value ?? 0) > 1 ? CareGuide.topicWords[top!.key] : nil,
                          help: day.helpPressed, home: day.homePressed, scamWarnings: day.scamWarnings)
    }
}

public struct CarerEvent: Codable, Equatable, Sendable {
    public var v = 1
    public var at: String
    /// "help", "home", "taken", "scam", "summary" or "overdue".
    public var kind: String
    public var text: String

    public init(at: Date, kind: String, text: String) {
        self.at = ISO8601DateFormatter().string(from: at); self.kind = kind; self.text = text
    }

    /// Help, a possible scam and an overdue dose wake the carer; the rest waits until they look.
    public var isAlert: Bool { ["help", "scam", "overdue"].contains(kind) }

    public static func help(_ p: CareProfile, at: Date) -> CarerEvent { CarerEvent(at: at, kind: "help", text: "\(p.callName) pressed Help on My Day.") }
    public static func home(_ p: CareProfile, at: Date) -> CarerEvent { CarerEvent(at: at, kind: "home", text: "\(p.callName) asked for the way home.") }
    public static func taken(_ p: CareProfile, medicine: String, at: Date, calendar: Calendar = .current) -> CarerEvent {
        CarerEvent(at: at, kind: "taken", text: "\(p.callName) took \(medicine.lowercasedFirst) at \(ClockTime.of(at, calendar: calendar).shown).")
    }
    public static func scam(_ p: CareProfile, at: Date) -> CarerEvent {
        CarerEvent(at: at, kind: "scam", text: "Olo warned \(p.callName) about a message that looked like a scam. Worth a call.")
    }
    public static func summary(_ p: CareProfile, at: Date, calendar: Calendar = .current) -> CarerEvent {
        CarerEvent(at: at, kind: "summary", text: CareGuide.carerSummary(p, now: at, calendar: calendar))
    }
    /// Doses more than an hour past their time and not taken.
    public static func overdue(_ p: CareProfile, now: Date, calendar: Calendar = .current) -> [(key: String, event: CarerEvent)] {
        let m = ClockTime.of(now, calendar: calendar).minutes
        let day = CareGuide.dayKey(now, calendar: calendar)
        return CareGuide.doses(p, now: now, calendar: calendar).compactMap { d in
            guard d.state == .due, m - d.time.minutes >= 60 else { return nil }
            return ("\(day).\(d.medicine.id.uuidString).\(d.time.minutes)",
                    CarerEvent(at: now, kind: "overdue", text: "\(p.callName) has not taken \(d.medicine.name.lowercasedFirst), due at \(d.time.shown)."))
        }
    }
}

// MARK: - The relay on helius-olo.io

public struct CarerRead: Decodable, Sendable {
    public struct Item: Decodable, Sendable { public var id: Int; public var kind: String; public var box: String; public var at: String }
    public var state: String?
    public var stateAt: String?
    public var events: [Item]
}

extension OloAPI {
    struct CarerPost: Encodable { let token: String; let kind: String; let box: String }
    struct CarerReadInput: Encodable { let token: String; let after: Int }
    struct CarerPushInput: Encodable { let token: String; let deviceToken: String; let sandbox: Bool }
    struct CarerToken: Encodable { let token: String }
    struct CarerOK: Decodable { let ok: Bool }

    /// Posts a sealed state ("state") or event ("event", or "alert" to wake the carer).
    public func carerPost(_ secret: CarerSecret, kind: String, box: String) async throws {
        let req = try TRPC.mutationRequest(base: base, path: "carer.post", input: CarerPost(token: secret.token, kind: kind, box: box), token: nil)
        _ = try await run(req, as: CarerOK.self)
    }

    public func carerRead(_ secret: CarerSecret, after: Int = 0) async throws -> CarerRead {
        let req = try TRPC.queryRequest(base: base, path: "carer.read", input: CarerReadInput(token: secret.token, after: after), token: nil)
        return try await run(req, as: CarerRead.self)
    }

    public func carerRegisterPush(_ secret: CarerSecret, deviceToken: String, sandbox: Bool) async throws {
        let req = try TRPC.mutationRequest(base: base, path: "carer.registerPush", input: CarerPushInput(token: secret.token, deviceToken: deviceToken, sandbox: sandbox), token: nil)
        _ = try await run(req, as: CarerOK.self)
    }

    public func carerUnlink(_ secret: CarerSecret) async throws {
        let req = try TRPC.mutationRequest(base: base, path: "carer.unlink", input: CarerToken(token: secret.token), token: nil)
        _ = try await run(req, as: CarerOK.self)
    }
}

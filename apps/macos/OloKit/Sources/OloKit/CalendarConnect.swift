import Foundation

/// Google Calendar, read only, through functions/olo-connect on Olo's own Supabase project.
///
/// Why here and not helius-olo.io's connectors.*: on 10 December 2026 that server answered "This server
/// has no database for connectors", so Google could not be connected at all. olo-connect does the same job
/// for the calendar: Connect opens Google's consent page in the browser, Google sends the browser back to
/// olo://connected, and from then on a question about your day fetches that day's events (times and
/// titles only) and sends them with the question, like the calendar on the device. The helius-olo.io
/// session goes with each call so the function knows whose calendar it is; the Google tokens stay on the
/// server, encrypted.
public final class CalendarConnect: @unchecked Sendable {
    /// Olo's own Supabase project (where Olo's accounts live), not the Commons one. The project ref is public
    /// (it is in the project URL); no key is needed or sent.
    public static let defaultBase = URL(string: "https://qykgvrbpwylqnpncqvto.supabase.co/functions/v1/olo-connect")!

    public struct Failure: Error, LocalizedError, Equatable {
        public var message: String
        public var status: Int
        public var errorDescription: String? { message }
        /// The function is not deployed yet (or this server has none).
        public var isMissing: Bool { status == 404 && message.contains("not deployed") }
    }

    /// One answer from `events`: what Google holds for the window, or why it could not be read.
    public struct Events: Equatable, Sendable {
        public var events: [PlanEvent]
        public var connected: Bool
        public var brokenReason: String?
    }

    private let base: URL
    private let tokenProvider: @Sendable () -> String?
    private let session: URLSession

    public init(base: URL = CalendarConnect.defaultBase, session: URLSession = .shared, token: @escaping @Sendable () -> String?) {
        self.base = base; self.session = session; self.tokenProvider = token
    }

    private func request(_ route: String, method: String, body: [String: String]? = nil) throws -> URLRequest {
        var req = URLRequest(url: base.appendingPathComponent(route))
        req.httpMethod = method
        req.timeoutInterval = 15
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        if let t = tokenProvider(), !t.isEmpty { req.setValue("Bearer \(t)", forHTTPHeaderField: "Authorization") }
        if let body {
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        return req
    }

    private func send(_ req: URLRequest) async throws -> Data {
        let (data, resp) = try await session.data(for: req)
        let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else { throw CalendarConnect.failure(data: data, status: status) }
        return data
    }

    static func failure(data: Data, status: Int) -> Failure {
        let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        if status == 404, obj?["error"] as? String != "not_found" {
            return Failure(message: "Google Calendar is not deployed on the server yet.", status: 404)
        }
        let msg = (obj?["message"] as? String) ?? (obj?["error"] as? String) ?? "The calendar service answered \(status)."
        return Failure(message: msg, status: status)
    }

    /// Whether Google can be connected here, and which account is.
    public func status() async throws -> ConnectorList {
        try JSONDecoder().decode(ConnectorList.self, from: try await send(try request("status", method: "GET")))
    }

    /// Google's consent page for this person.
    public func start(returnTo: String = "olo://connected") async throws -> URL {
        let data = try await send(try request("start", method: "POST", body: ["returnTo": returnTo]))
        let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        guard let s = obj?["url"] as? String, let url = URL(string: s), url.scheme == "https", url.host == "accounts.google.com" else {
            throw Failure(message: "The server sent an address that is not Google's consent page.", status: 0)
        }
        return url
    }

    /// The events between two times (at most eight days), from every calendar shown in Google Calendar.
    public func events(from: Date, to: Date) async throws -> Events {
        let f = ISO8601DateFormatter()
        let data = try await send(try request("events", method: "POST", body: ["from": f.string(from: from), "to": f.string(from: to)]))
        return CalendarConnect.parseEvents(data)
    }

    public func disconnect() async throws {
        _ = try await send(try request("disconnect", method: "POST", body: [:]))
    }

    /// The events answer as PlanEvents. An all-day event's dates are read in this device's time zone, as
    /// Google means them; a timed event's ISO times are exact.
    public static func parseEvents(_ data: Data, calendar: Calendar = .current) -> Events {
        let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        let iso = ISO8601DateFormatter()
        let isoFrac = ISO8601DateFormatter()
        isoFrac.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let day = DateFormatter()
        day.calendar = calendar; day.timeZone = calendar.timeZone; day.locale = Locale(identifier: "en_US_POSIX"); day.dateFormat = "yyyy-MM-dd"
        var out: [PlanEvent] = []
        for e in obj["events"] as? [[String: Any]] ?? [] {
            guard let title = e["title"] as? String, let s = e["start"] as? String, let en = e["end"] as? String else { continue }
            let allDay = (e["allDay"] as? Bool) ?? false
            let start = allDay ? day.date(from: s) : (iso.date(from: s) ?? isoFrac.date(from: s))
            let end = allDay ? day.date(from: en) : (iso.date(from: en) ?? isoFrac.date(from: en))
            guard let start, let end else { continue }
            out.append(PlanEvent(title: title, start: start, end: max(end, start), allDay: allDay))
        }
        return Events(events: out, connected: (obj["connected"] as? Bool) ?? !out.isEmpty, brokenReason: obj["brokenReason"] as? String)
    }
}

extension DayPlan {
    /// The device's calendar and Google's together, without the same event twice: a Google account added
    /// to Calendar on the iPhone or Mac shows its events in both, so an event with the same title (case and
    /// spacing aside) starting in the same minute is kept once.
    public static func merge(_ first: [PlanEvent], _ second: [PlanEvent]) -> [PlanEvent] {
        func key(_ e: PlanEvent) -> String {
            let t = e.title.lowercased().split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
            return "\(t)|\(Int(e.start.timeIntervalSince1970 / 60))|\(e.allDay)"
        }
        var seen = Set(first.map(key))
        var out = first
        for e in second where !seen.contains(key(e)) { seen.insert(key(e)); out.append(e) }
        return out
    }
}

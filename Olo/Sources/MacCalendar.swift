import EventKit
import Foundation
import OloKit

/// The calendar for a question about the asker's own day, week or schedule (OloKit DayQuestion), the same
/// as the iPhone app: Calendar on this Mac (every account it holds) and, when connected, Google Calendar
/// through olo-connect, merged without the same event twice. Access to the Mac's calendar is asked for the
/// first time such a question is asked, never before. Times and titles only; nothing is kept.
@MainActor
final class MacCalendar {
    private let store = EKEventStore()
    /// "Use my calendar when I ask about my day". On unless turned off in Settings.
    nonisolated static let inChatKey = "olo.calendarInChat"
    nonisolated static var inChat: Bool { (UserDefaults.standard.object(forKey: inChatKey) as? Bool) ?? true }
    /// Set by the Connectors panel when Google Calendar is connected and working.
    nonisolated static let googleLinkedKey = "olo.googleCalendar"

    var allowed: Bool { EKEventStore.authorizationStatus(for: .event) == .fullAccess }
    var undecided: Bool { EKEventStore.authorizationStatus(for: .event) == .notDetermined }

    /// The calendar to send with a question about the day, and a line for each calendar that could not be
    /// read (shown under the answer). Neither when the question is not about the day.
    func attachment(for question: String, google: CalendarConnect?) async -> (attachment: Attachment?, notes: [String]) {
        guard DayQuestion.span(question) != nil else { return (nil, []) }
        guard MacCalendar.inChat else { return (nil, ["Your calendar was not sent because Use my calendar is off in Settings."]) }
        if undecided { _ = try? await store.requestFullAccessToEvents() }
        let cal = Calendar.current
        let now = Date()
        let start = cal.startOfDay(for: now)
        let end = cal.date(byAdding: .day, value: 8, to: start) ?? now
        var notes: [String] = []
        var events: [PlanEvent] = []
        let deviceRead = allowed
        if deviceRead {
            events = store.events(matching: store.predicateForEvents(withStart: start, end: end, calendars: nil)).map { e in
                PlanEvent(title: e.title ?? "Busy", start: e.startDate, end: e.endDate, allDay: e.isAllDay, location: e.location)
            }
        }
        var usedGoogle = false
        if let google, UserDefaults.standard.bool(forKey: MacCalendar.googleLinkedKey) {
            // At most four seconds: a slow Google must not hold up the answer.
            let g = await MacCalendar.within(4) { try await google.events(from: start, to: end) }
            switch g {
            case .some(let r) where r.brokenReason != nil:
                notes.append("Google Calendar was not read: \(r.brokenReason ?? ""). Reconnect it in Connectors.")
            case .some(let r) where r.connected:
                events = DayPlan.merge(events, r.events)
                usedGoogle = true
            case .some:
                UserDefaults.standard.set(false, forKey: MacCalendar.googleLinkedKey)
            case .none:
                notes.append("Google Calendar could not be read just now.")
            }
        }
        if !deviceRead, !usedGoogle {
            notes.append("Your calendar was not sent because Olo is not allowed to read it. Allow it in System Settings, Privacy and Security, Calendars, or connect Google Calendar in Connectors.")
            return (nil, notes)
        }
        return (DayPlan.attachment(for: question, now: now, events: events, calendar: cal), notes)
    }

    /// The value of `work`, or nil if it failed or took longer than `seconds`.
    nonisolated static func within<T: Sendable>(_ seconds: Double, _ work: @escaping @Sendable () async throws -> T) async -> T? {
        await withTaskGroup(of: T?.self) { group in
            group.addTask { try? await work() }
            group.addTask { try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000)); return nil }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
    }
}

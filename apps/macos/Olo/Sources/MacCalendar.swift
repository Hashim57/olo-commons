import EventKit
import Foundation
import OloKit

/// The Mac's calendar (Calendar.app and every account it holds), read on this Mac for a question about
/// the asker's own day, week or schedule (OloKit DayQuestion), the same as the iPhone app. Access is asked
/// for the first time such a question is asked, never before. Times and titles only; nothing else is read
/// into the question and nothing is kept.
@MainActor
final class MacCalendar {
    private let store = EKEventStore()
    /// "Use my calendar when I ask about my day". On unless turned off in Settings.
    nonisolated static let inChatKey = "olo.calendarInChat"
    nonisolated static var inChat: Bool { (UserDefaults.standard.object(forKey: inChatKey) as? Bool) ?? true }

    var allowed: Bool { EKEventStore.authorizationStatus(for: .event) == .fullAccess }
    var undecided: Bool { EKEventStore.authorizationStatus(for: .event) == .notDetermined }

    /// The calendar to send with a question about the day, asking for access once if it was never asked.
    /// Returns the attachment, or the reason it was not sent (shown under the answer), or neither when the
    /// question is not about the day.
    func attachment(for question: String) async -> (attachment: Attachment?, withheld: String?) {
        guard DayQuestion.span(question) != nil else { return (nil, nil) }
        guard MacCalendar.inChat else { return (nil, "Your calendar was not sent because Use my calendar is off in Settings.") }
        if undecided { _ = try? await store.requestFullAccessToEvents() }
        guard allowed else { return (nil, "Your calendar was not sent because Olo is not allowed to read it. Allow it in System Settings, Privacy and Security, Calendars.") }
        let cal = Calendar.current
        let now = Date()
        let start = cal.startOfDay(for: now)
        let end = cal.date(byAdding: .day, value: 8, to: start) ?? now
        let events = store.events(matching: store.predicateForEvents(withStart: start, end: end, calendars: nil)).map { e in
            PlanEvent(title: e.title ?? "Busy", start: e.startDate, end: e.endDate, allDay: e.isAllDay, location: e.location)
        }
        return (DayPlan.attachment(for: question, now: now, events: events, calendar: cal), nil)
    }
}

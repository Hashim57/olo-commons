import EventKit
import Foundation
import OloKit

/// A reminder as the Today screen shows it.
struct ReminderItem: Identifiable, Equatable {
    let id: String
    var title: String
    var due: Date?
}

/// The bridge to the iPhone's calendar and reminders. It reads on the device and hands back plain
/// values; nothing here sends anything anywhere.
@MainActor
final class CalendarBridge: ObservableObject {
    private let store = EKEventStore()
    @Published var eventsAllowed = false
    @Published var remindersAllowed = false
    @Published var today: [PlanEvent] = []
    @Published var upcoming: [PlanEvent] = []
    @Published var habits: [String] = []
    @Published var reminders: [ReminderItem] = []
    private(set) var past: [PlanEvent] = []

    init() { refreshStatus() }

    func refreshStatus() {
        eventsAllowed = EKEventStore.authorizationStatus(for: .event) == .fullAccess
        remindersAllowed = EKEventStore.authorizationStatus(for: .reminder) == .fullAccess
    }

    func requestEvents() async {
        eventsAllowed = (try? await store.requestFullAccessToEvents()) ?? false
        await reload()
    }

    func requestReminders() async {
        remindersAllowed = (try? await store.requestFullAccessToReminders()) ?? false
        await reload()
    }

    private func events(from: Date, to: Date) -> [PlanEvent] {
        guard eventsAllowed else { return [] }
        let predicate = store.predicateForEvents(withStart: from, end: to, calendars: nil)
        return store.events(matching: predicate).map { e in
            PlanEvent(title: e.title ?? "Busy", start: e.startDate, end: e.endDate, allDay: e.isAllDay, location: e.location)
        }
    }

    /// Reads today, the week ahead and the last four weeks, and works out the habits.
    func reload() async {
        refreshStatus()
        let cal = Calendar.current
        let now = Date()
        let start = cal.startOfDay(for: now)
        let weekAhead = cal.date(byAdding: .day, value: 7, to: start) ?? now
        let monthBack = cal.date(byAdding: .day, value: -28, to: start) ?? now
        let ahead = events(from: start, to: weekAhead)
        today = DayPlan.agenda(ahead, on: now, calendar: cal)
        upcoming = ahead
        past = events(from: monthBack, to: start)
        habits = DayPlan.habits(past, calendar: cal)
        reminders = await dueReminders(until: cal.date(byAdding: .day, value: 1, to: start) ?? now)
    }

    private func dueReminders(until end: Date) async -> [ReminderItem] {
        guard remindersAllowed else { return [] }
        let predicate = store.predicateForIncompleteReminders(withDueDateStarting: nil, ending: end, calendars: nil)
        return await withCheckedContinuation { continuation in
            store.fetchReminders(matching: predicate) { found in
                let items = (found ?? []).map { r in
                    ReminderItem(id: r.calendarItemIdentifier, title: r.title ?? "Reminder", due: r.dueDateComponents.flatMap { Calendar.current.date(from: $0) })
                }
                continuation.resume(returning: items.sorted { ($0.due ?? .distantFuture) < ($1.due ?? .distantFuture) })
            }
        }
    }

    /// The preference behind "Use my calendar when I ask about my day". On unless turned off.
    nonisolated static let inChatKey = "olo.calendarInChat"
    nonisolated static var inChat: Bool { (UserDefaults.standard.object(forKey: inChatKey) as? Bool) ?? true }

    /// The next eight days of events and today's reminders, read fresh from the device, for a question
    /// about the asker's own day (AppModel.dayAttachment); nil when calendar access is not allowed or "Use
    /// my calendar when I ask about my day" is off. Times and titles are all that is used from them.
    func deviceDay() -> (events: [PlanEvent], reminders: [String])? {
        refreshStatus()
        guard eventsAllowed, CalendarBridge.inChat else { return nil }
        let cal = Calendar.current
        let now = Date()
        let start = cal.startOfDay(for: now)
        let end = cal.date(byAdding: .day, value: 8, to: start) ?? now
        let reminderTitles = remindersAllowed ? reminders.filter { r in r.due.map { cal.isDate($0, inSameDayAs: now) || $0 < now } ?? true }.map(\.title) : []
        return (events(from: start, to: end), reminderTitles)
    }

    /// Why a question about the day went without the calendar, to show under the answer; nil when it went.
    func withheldReason() -> String? {
        refreshStatus()
        if !eventsAllowed { return "Your iPhone calendar was not sent because Olo is not allowed to read it. Allow it on the Today tab." }
        if !CalendarBridge.inChat { return "Your iPhone calendar was not sent because Use my calendar is off in Settings." }
        return nil
    }

    func addReminder(_ title: String, due: Date?) async -> Bool {
        if !remindersAllowed { await requestReminders() }
        guard remindersAllowed, let list = store.defaultCalendarForNewReminders() else { return false }
        let r = EKReminder(eventStore: store)
        r.title = title
        r.calendar = list
        if let due { r.dueDateComponents = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: due) }
        do { try store.save(r, commit: true) } catch { return false }
        await reload()
        return true
    }

    /// Puts a block in the default calendar (Fill a gap). Only when the person presses Block it.
    func addEvent(title: String, start: Date, end: Date) async -> Bool {
        if !eventsAllowed { await requestEvents() }
        guard eventsAllowed, let cal = store.defaultCalendarForNewEvents else { return false }
        let e = EKEvent(eventStore: store)
        e.title = title
        e.startDate = start
        e.endDate = end
        e.calendar = cal
        e.notes = "Blocked by Olo from your reminders."
        do { try store.save(e, span: .thisEvent, commit: true) } catch { return false }
        await reload()
        return true
    }

    /// How many reminders were ticked off today, for the evening replay.
    func completedToday() async -> Int {
        guard remindersAllowed else { return 0 }
        let start = Calendar.current.startOfDay(for: Date())
        let predicate = store.predicateForCompletedReminders(withCompletionDateStarting: start, ending: Date(), calendars: nil)
        return await withCheckedContinuation { continuation in
            store.fetchReminders(matching: predicate) { found in continuation.resume(returning: found?.count ?? 0) }
        }
    }

    /// Open reminders, due or not, for Fill a gap and the replay.
    func openReminderTitles() async -> [String] {
        guard remindersAllowed else { return [] }
        let predicate = store.predicateForIncompleteReminders(withDueDateStarting: nil, ending: nil, calendars: nil)
        return await withCheckedContinuation { continuation in
            store.fetchReminders(matching: predicate) { found in
                continuation.resume(returning: (found ?? []).compactMap { $0.title }.filter { !$0.isEmpty })
            }
        }
    }

    func complete(_ item: ReminderItem) async {
        guard let r = store.calendarItem(withIdentifier: item.id) as? EKReminder else { return }
        r.isCompleted = true
        try? store.save(r, commit: true)
        await reload()
    }
}

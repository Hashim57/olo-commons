import Foundation

/// A question about the asker's own day, week or schedule, and the calendar text that goes with it.
///
/// Why: on 10 December 2026 Hashim asked the iPhone app "Can you tell me what's in my calendar for
/// today" with Calendar allowed and 21 events on the Today screen, and Olo answered that it had no
/// access to his calendar. The calendar was only ever sent through Plan my day. Now a question about
/// your own day carries the times and titles from the calendar on the device, fenced like any other
/// attachment and named on the question, so the answer can use it and you can see that it did.
/// Pure functions, no I/O: the apps read the calendar and hand the events in.
public enum DayQuestion {
    public enum Span: String, Equatable, Sendable { case today, tomorrow, week }

    /// Words that put a question about a schedule.
    static let scheduleWords = [
        "calendar", "calender", "schedule", "agenda", "diary", "my day", "my week", "my morning", "my afternoon", "my evening",
        "plan today", "plan tomorrow", "plan my", "planning my", "free time", "free slot", "free stretch", "am i free", "when am i free",
        "am i busy", "how busy", "meeting", "meetings", "appointment", "appointments", "what's on", "what is on", "whats on",
        "what do i have", "what have i got", "what's next", "what is next", "whats next", "next event", "fit in", "focus time",
        "focused work", "my events", "my reminders", "to do today", "my tasks",
    ]

    /// The person, not the world: "my", "me", "I". "The calendar of the French Revolution" is not about them.
    static let personal = try! NSRegularExpression(pattern: #"(?<![\w'])(?:my|me|i|i'm|im|i've|ive|mine)(?![\w'])"#, options: [.caseInsensitive])

    /// Today, tomorrow or the week ahead when the question is about the asker's own schedule; nil otherwise.
    public static func span(_ question: String) -> Span? {
        let q = " " + question.lowercased().replacingOccurrences(of: "\u{2019}", with: "'") + " "
        let range = NSRange(q.startIndex..., in: q)
        guard personal.firstMatch(in: q, range: range) != nil || q.hasPrefix(" plan ") else { return nil }
        guard scheduleWords.contains(where: { q.contains($0) }) else { return nil }
        if q.contains("tomorrow") { return .tomorrow }
        if q.contains("week") { return .week }
        return .today
    }
}

extension DayPlan {
    /// The calendar text sent with a question about the day: the span's events as times and titles, the
    /// time now, and the reminders due, nothing else (no notes, no attendees, no locations).
    public static func context(span: DayQuestion.Span, now: Date, events: [PlanEvent], reminders: [String] = [], calendar: Calendar = .current) -> String {
        let startToday = calendar.startOfDay(for: now)
        func day(_ offset: Int) -> Date { calendar.date(byAdding: .day, value: offset, to: startToday) ?? startToday }
        func heading(_ d: Date) -> String {
            let f = DateFormatter()
            f.calendar = calendar; f.timeZone = calendar.timeZone; f.locale = Locale(identifier: "en_GB")
            f.dateFormat = "EEEE d MMMM"
            return f.string(from: d)
        }
        func lines(_ d: Date) -> [String] {
            agenda(events, on: d, calendar: calendar).map { e in
                e.allDay ? "- All day: \(e.title)" : "- \(clock(e.start, calendar)) to \(clock(e.end, calendar)): \(e.title)"
            }
        }
        var out = ["It is \(heading(now)), \(clock(now, calendar)) now (\(calendar.timeZone.identifier))."]
        let days: [(String, Date)]
        switch span {
        case .today: days = [("Today", day(0))]
        case .tomorrow: days = [("Tomorrow", day(1))]
        case .week: days = (0..<7).map { i in (i == 0 ? "Today" : i == 1 ? "Tomorrow" : heading(day(i)), day(i)) }
        }
        for (label, d) in days {
            let l = lines(d)
            let title = label == heading(d) ? label : "\(label), \(heading(d))"
            out.append(l.isEmpty ? "\(title): nothing in the calendar." : "\(title):\n" + l.joined(separator: "\n"))
        }
        let due = reminders.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        if span == .today, !due.isEmpty { out.append("Reminders due today:\n" + due.prefix(20).map { "- \($0)" }.joined(separator: "\n")) }
        return out.joined(separator: "\n\n")
    }

    /// How many events the span holds, for the label on the question ("today, 21 events").
    public static func count(span: DayQuestion.Span, now: Date, events: [PlanEvent], calendar: Calendar = .current) -> Int {
        let start = calendar.startOfDay(for: now)
        let offsets: [Int] = span == .today ? [0] : span == .tomorrow ? [1] : Array(0..<7)
        return offsets.reduce(0) { n, i in n + agenda(events, on: calendar.date(byAdding: .day, value: i, to: start) ?? start, calendar: calendar).count }
    }

    /// The name shown on the question, so the person sees their calendar went with it.
    public static func contextName(span: DayQuestion.Span, count: Int) -> String {
        let when = span == .today ? "today" : span == .tomorrow ? "tomorrow" : "the next 7 days"
        return "Your calendar, \(when) (\(count) event\(count == 1 ? "" : "s"))"
    }

    /// The attachment for a question, or nil when the question is not about the asker's day.
    public static func attachment(for question: String, now: Date, events: [PlanEvent], reminders: [String] = [], calendar: Calendar = .current) -> Attachment? {
        guard let span = DayQuestion.span(question) else { return nil }
        let n = count(span: span, now: now, events: events, calendar: calendar)
        return Attachment(kind: .calendar, name: contextName(span: span, count: n),
                          text: context(span: span, now: now, events: events, reminders: reminders, calendar: calendar))
    }
}

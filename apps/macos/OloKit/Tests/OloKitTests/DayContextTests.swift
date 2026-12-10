import XCTest
@testable import OloKit

/// A question about the asker's own day carries the calendar on the device (10 December 2026: Olo said it
/// had no access to a calendar the Today screen was showing). Any other question carries nothing.
final class DayContextTests: XCTestCase {
    var cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/London")!
        c.locale = Locale(identifier: "en_GB")
        return c
    }()

    func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        cal.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
    }
    func event(_ title: String, _ day: Int, _ from: Int, _ to: Int) -> PlanEvent {
        PlanEvent(title: title, start: at(day, from), end: at(day, to), allDay: false)
    }

    func testQuestionsAboutYourOwnDayAreRecognised() {
        XCTAssertEqual(DayQuestion.span("Can you tell me what's in my calendar for today"), .today)
        XCTAssertEqual(DayQuestion.span("Can you tell me what\u{2019}s in my calender for today"), .today)
        XCTAssertEqual(DayQuestion.span("Help me plan my day"), .today)
        XCTAssertEqual(DayQuestion.span("When am I free this afternoon?"), .today)
        XCTAssertEqual(DayQuestion.span("What do I have tomorrow?"), .tomorrow)
        XCTAssertEqual(DayQuestion.span("What is in my calendar tomorrow?"), .tomorrow)
        XCTAssertEqual(DayQuestion.span("How busy is my week?"), .week)
        XCTAssertEqual(DayQuestion.span("Plan today around a two hour focus block"), .today)
    }

    func testQuestionsAboutTheWorldAreNot() {
        XCTAssertNil(DayQuestion.span("What calendar did the French Revolution use?"))
        XCTAssertNil(DayQuestion.span("Explain the Gregorian calendar reform"))
        XCTAssertNil(DayQuestion.span("Summarise my unread email"))
        XCTAssertNil(DayQuestion.span("Write me a poem about the sea"))
        XCTAssertNil(DayQuestion.span(""))
    }

    func testTheContextIsTimesTitlesAndTheTimeNowForTheSpanOnly() {
        let events = [event("Standup", 10, 9, 10), event("Pitch", 10, 14, 15), event("Dentist", 11, 8, 9)]
        let today = DayPlan.context(span: .today, now: at(10, 9, 11), events: events, reminders: ["Send invoice", " "], calendar: cal)
        XCTAssertEqual(today, """
        It is Thursday 10 December, 09:11 now (Europe/London).

        Today, Thursday 10 December:
        - 09:00 to 10:00: Standup
        - 14:00 to 15:00: Pitch

        Reminders due today:
        - Send invoice
        """)
        let tomorrow = DayPlan.context(span: .tomorrow, now: at(10, 9), events: events, reminders: ["Send invoice"], calendar: cal)
        XCTAssertTrue(tomorrow.contains("Tomorrow, Friday 11 December:\n- 08:00 to 09:00: Dentist"))
        XCTAssertFalse(tomorrow.contains("Standup"))
        XCTAssertFalse(tomorrow.contains("Send invoice"))
        let week = DayPlan.context(span: .week, now: at(10, 9), events: events, calendar: cal)
        XCTAssertTrue(week.contains("Saturday 12 December: nothing in the calendar."))
        XCTAssertTrue(week.contains("Wednesday 16 December: nothing in the calendar."))
        XCTAssertFalse(week.contains("Thursday 17 December"))
    }

    func testTheAttachmentIsNamedSoTheQuestionShowsItWasUsed() {
        let events = [event("Standup", 10, 9, 10), event("Pitch", 10, 14, 15)]
        let a = DayPlan.attachment(for: "What's on my calendar today?", now: at(10, 9), events: events, calendar: cal)
        XCTAssertEqual(a?.kind, .calendar)
        XCTAssertEqual(a?.name, "Your calendar, today (2 events)")
        XCTAssertNil(DayPlan.attachment(for: "Who won the 1966 World Cup?", now: at(10, 9), events: events, calendar: cal))
        XCTAssertEqual(DayPlan.contextName(span: .week, count: 1), "Your calendar, the next 7 days (1 event)")
        let composed = MessageComposer.compose(question: "What's on my calendar today?", attachments: [a!])
        XCTAssertTrue(composed.content.hasPrefix("--- From my own calendar on this device, shared because I asked about my day: Your calendar, today (2 events) ---"))
        XCTAssertTrue(composed.content.hasSuffix("What's on my calendar today?"))
    }
}

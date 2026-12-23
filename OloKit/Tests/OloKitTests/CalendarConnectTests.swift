import XCTest
@testable import OloKit

/// Google Calendar through olo-connect: the events answer read into PlanEvents, and the device's
/// calendar and Google's merged without the same event twice.
final class CalendarConnectTests: XCTestCase {
    var cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/London")!
        return c
    }()

    func testEventsAreReadWithAllDayDatesInTheLocalZone() {
        let json = #"{"connected":true,"events":[{"title":"Standup","start":"2026-12-10T09:00:00Z","end":"2026-12-10T09:15:00Z","allDay":false},{"title":"Birthday","start":"2026-12-10","end":"2026-12-11","allDay":true},{"title":"Broken","start":"soon","end":"later","allDay":false}]}"#
        let r = CalendarConnect.parseEvents(Data(json.utf8), calendar: cal)
        XCTAssertTrue(r.connected)
        XCTAssertEqual(r.events.map(\.title), ["Standup", "Birthday"])
        XCTAssertEqual(r.events[0].start, ISO8601DateFormatter().date(from: "2026-12-10T09:00:00Z"))
        XCTAssertEqual(r.events[1].start, cal.date(from: DateComponents(year: 2026, month: 12, day: 10)))
        XCTAssertTrue(r.events[1].allDay)
        XCTAssertEqual(DayPlan.agenda(r.events, on: cal.date(from: DateComponents(year: 2026, month: 12, day: 10, hour: 12))!, calendar: cal).count, 2)
    }

    func testABrokenConnectionSaysWhy() {
        let r = CalendarConnect.parseEvents(Data(#"{"events":[],"connected":true,"brokenReason":"Google access was removed or expired"}"#.utf8))
        XCTAssertEqual(r.brokenReason, "Google access was removed or expired")
        XCTAssertTrue(r.events.isEmpty)
    }

    func testAMissingFunctionIsToldApartFromAnUnknownRoute() {
        XCTAssertTrue(CalendarConnect.failure(data: Data("Function not found".utf8), status: 404).isMissing)
        XCTAssertFalse(CalendarConnect.failure(data: Data(#"{"error":"not_found","message":"Use status"}"#.utf8), status: 404).isMissing)
        XCTAssertEqual(CalendarConnect.failure(data: Data(#"{"error":"sign_in_required","message":"Sign in to Olo first."}"#.utf8), status: 401).message, "Sign in to Olo first.")
    }

    func testMergeKeepsTheSameEventOnce() {
        let t = ISO8601DateFormatter().date(from: "2026-12-10T09:00:00Z")!
        let device = [PlanEvent(title: "Standup", start: t, end: t.addingTimeInterval(900))]
        let google = [PlanEvent(title: "standup ", start: t.addingTimeInterval(20), end: t.addingTimeInterval(900)),
                      PlanEvent(title: "Pitch", start: t.addingTimeInterval(3600), end: t.addingTimeInterval(7200))]
        XCTAssertEqual(DayPlan.merge(device, google).map(\.title), ["Standup", "Pitch"])
        XCTAssertEqual(DayPlan.merge([], google).count, 2)
    }
}

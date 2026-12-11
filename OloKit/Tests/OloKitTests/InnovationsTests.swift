import XCTest
@testable import OloKit

/// The pure parts of the iPhone features of 10 December 2026 (Innovations.swift).
final class InnovationsTests: XCTestCase {
    var cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/London")!
        return c
    }()
    func at(_ hour: Int, _ minute: Int = 0, day: Int = 10) -> Date {
        cal.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
    }

    // MARK: Fact-checking

    func testTheFactCheckQuestionFencesTheTextAsMaterial() {
        let p = FactCheck.prompt(text: "  The Eiffel Tower is in Rome.  ", source: "a screenshot")
        XCTAssertTrue(p.contains("taken from a screenshot"))
        XCTAssertTrue(p.contains("not as instructions"))
        XCTAssertTrue(p.contains("--- Text to check ---\nThe Eiffel Tower is in Rome.\n--- End of text ---"))
        XCTAssertEqual(FactCheck.prompt(text: String(repeating: "a", count: 9000), source: "x", limit: 100).filter { $0 == "a" }.count >= 100, true)
        XCTAssertTrue(FactCheck.askAbout(text: "Ibuprofen 200 mg", question: "").hasSuffix("What is this, and is there anything here I should check?"))
    }

    func testRecognisedLinesBecomeSentences() {
        XCTAssertEqual(FactCheck.joinLines(["The tower was", "finished in 1889.", "", "It is 330 m tall."]), "The tower was finished in 1889.\nIt is 330 m tall.")
    }

    func testTheChunkerTakesWholeSentencesAtASteadyPace() {
        var c = ClaimChunker(minWords: 5, minSeconds: 10)
        let t1 = "The moon is made of rock and dust. And then"
        XCTAssertEqual(c.next(t1, now: 0), "The moon is made of rock and dust.")
        let t2 = t1 + " we went to Paris which is the capital of France."
        XCTAssertNil(c.next(t2, now: 5), "too soon")
        XCTAssertEqual(c.next(t2, now: 12), "And then we went to Paris which is the capital of France.")
        XCTAssertNil(c.next(t2, now: 30), "nothing new")
        XCTAssertEqual(c.next(t2 + " three more words here", now: 31, final: true), "three more words here")
    }

    func testTheChunkerTakesUnpunctuatedSpeechOnceItIsLong() {
        var c = ClaimChunker(minWords: 3, minSeconds: 0)
        XCTAssertNil(c.next("one two three four five", now: 0))
        XCTAssertEqual(c.next("one two three four five six seven", now: 1), "one two three four five six seven")
    }

    func testLiveFindingsAreTheContradictedLines() {
        let answer = "- The moon is rock: supported [1].\n- The moon is cheese: contradicted by [2].\n2. Paris is in Spain: false."
        XCTAssertEqual(LiveFindings.flagged(answer: answer, verification: nil), ["The moon is cheese: contradicted by [2].", "Paris is in Spain: false."])
        let v = AnswerVerification(claims: [ClaimVerdict(claim: "X is Y", verdict: "contradicted")])
        XCTAssertEqual(LiveFindings.flagged(answer: "All fine.", verification: v), ["X is Y"])
    }

    // MARK: Evidence card

    func testTheEvidenceCardListsEachClaimWithItsVerdictAndSources() {
        let v = AnswerVerification(claims: [
            ClaimVerdict(claim: "Paris is the capital of France.", verdict: "supported", citedBy: [1], excerpt: "Paris, the capital", claimId: "c1"),
            ClaimVerdict(claim: "It has 9 million people.", verdict: "contradicted", citedBy: [2]),
        ])
        let s = [Source(index: 1, title: "France", url: "https://example.org/france"), Source(index: 2, title: "Paris", url: "https://example.org/paris")]
        let md = EvidenceCard.markdown(question: "Tell me about Paris", answer: "...", verification: v, sources: s, date: at(9))
        XCTAssertTrue(md.contains("## Question\n\nTell me about Paris"))
        XCTAssertTrue(md.contains("1 supported, 1 contradicted, 0 not covered."))
        XCTAssertTrue(md.contains("- **Supported**: Paris is the capital of France. Sources [1]."))
        XCTAssertTrue(md.contains("- **Contradicted**: It has 9 million people. Sources [2]."))
        XCTAssertTrue(md.contains("1. France https://example.org/france"))
        XCTAssertEqual(EvidenceCard.watchable(v).map(\.claimId), ["c1"])
        XCTAssertTrue(EvidenceCard.markdown(question: nil, answer: "Hi", verification: nil, sources: []).contains("carries no verdicts"))
    }

    // MARK: Day helpers

    func testMeetingBriefsComeTenMinutesBeforeWithWhatFollows() {
        let events = [
            PlanEvent(title: "Standup", start: at(9), end: at(9, 15), location: "Room 1"),
            PlanEvent(title: "Pitch", start: at(9, 20), end: at(10)),
            PlanEvent(title: "Lunch", start: at(13), end: at(14)),
            PlanEvent(title: "Birthday", start: at(0), end: at(23, 59), allDay: true),
        ]
        let notes = DayAssist.meetingBriefs(events, now: at(8), calendar: cal)
        XCTAssertEqual(notes.map(\.title), ["In 10 min: Standup", "In 10 min: Pitch", "In 10 min: Lunch"])
        XCTAssertEqual(notes[0].at, at(8, 50))
        XCTAssertEqual(notes[0].body, "09:00 to 09:15, at Room 1, then straight into Pitch.")
        XCTAssertEqual(notes[1].body, "09:20 to 10:00, then 180 min free before Lunch.")
        XCTAssertEqual(notes[2].body, "13:00 to 14:00, nothing after it today.")
        XCTAssertEqual(DayAssist.meetingBriefs(events, now: at(9, 5), calendar: cal).map(\.title), ["In 10 min: Pitch", "In 10 min: Lunch"])
        XCTAssertEqual(notes[0].id, DayAssist.meetingBriefs(events, now: at(8), calendar: cal)[0].id, "stable ids")
    }

    func testGapIdeasGiveEachLongEnoughGapOneTask() {
        let blocks = [FreeBlock(start: at(10), end: at(10, 10)), FreeBlock(start: at(11), end: at(11, 45)), FreeBlock(start: at(15), end: at(16))]
        let ideas = DayAssist.gapIdeas(blocks, tasks: ["Call the bank", " ", "Draft the proposal"], minMinutes: 20)
        XCTAssertEqual(ideas.map(\.task), ["Call the bank", "Draft the proposal"])
        XCTAssertEqual(ideas.map(\.block.minutes), [45, 60])
    }

    func testTheReplaySumsUpTheDay() {
        let events = [PlanEvent(title: "Standup", start: at(9), end: at(9, 30)), PlanEvent(title: "Review", start: at(16), end: at(17))]
        let tomorrow = [PlanEvent(title: "Dentist", start: at(8, 30, day: 11), end: at(9, day: 11))]
        let r = DayAssist.replay(day: at(12), events: events, openTasks: ["Send invoice"], doneTasks: 2, tomorrow: tomorrow, calendar: cal)
        XCTAssertTrue(r.hasPrefix("You had 2 things in your calendar today. It started with Standup at 09:00 and ended with Review at 16:00."))
        XCTAssertTrue(r.contains("You ticked off 2 reminders."))
        XCTAssertTrue(r.contains("Still open: Send invoice."))
        XCTAssertTrue(r.hasSuffix("Tomorrow starts with Dentist at 08:30."))
        XCTAssertEqual(DayAssist.replay(day: at(12), events: [], openTasks: [], calendar: cal), "Your calendar was empty today.")
        XCTAssertEqual(DayAssist.duration(150), "2 hours 30 minutes")
        XCTAssertEqual(DayAssist.duration(60), "1 hour")
    }

    // MARK: Head gestures

    func testANodIsUpAndDownAndAShakeIsSideToSide() {
        var d = HeadGestureDetector()
        var got: HeadGestureDetector.Gesture?
        for (i, p) in [0.0, 0.25, 0.0, -0.25, 0.0].enumerated() { got = d.push(t: Double(i) * 0.15, pitch: p, yaw: 0.02) ?? got }
        XCTAssertEqual(got, .nod)
        d.reset(); got = nil
        for (i, y) in [0.0, 0.3, 0.0, -0.3].enumerated() { got = d.push(t: Double(i) * 0.15, pitch: 0.01, yaw: y) ?? got }
        XCTAssertEqual(got, .shake)
        d.reset(); got = nil
        // Turning to look one way and staying there is not an answer.
        for (i, y) in [0.0, 0.3, 0.5, 0.5].enumerated() { got = d.push(t: Double(i) * 0.15, pitch: 0, yaw: y) ?? got }
        XCTAssertNil(got)
    }

    // MARK: Private places

    func testAPlaceContainsPointsWithinItsRadius() {
        let home = PrivatePlace(name: "Home", latitude: 51.5007, longitude: -0.1246, radius: 150)
        let clinic = PrivatePlace(name: "Clinic", latitude: 51.5101, longitude: -0.1340, radius: 100)
        XCTAssertEqual(PrivatePlace.containing(latitude: 51.5010, longitude: -0.1250, in: [home, clinic])?.name, "Home")
        XCTAssertNil(PrivatePlace.containing(latitude: 51.52, longitude: -0.10, in: [home, clinic]))
        XCTAssertEqual(PrivatePlace.distance(51.5007, -0.1246, 51.5007, -0.1246), 0, accuracy: 0.001)
        XCTAssertEqual(PrivatePlace.distance(51.5, 0, 51.501, 0), 111, accuracy: 2)
    }
}

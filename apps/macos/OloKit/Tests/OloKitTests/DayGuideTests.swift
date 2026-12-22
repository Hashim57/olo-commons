import XCTest
@testable import OloKit

final class DayGuideTests: XCTestCase {
    var cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/London")!
        return c
    }()

    func at(_ hour: Int, _ minute: Int = 0, day: Int = 22) -> Date {
        cal.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
    }

    var maggie: CareProfile { CareProfile.example(today: at(9), calendar: cal) }

    // MARK: Greeting and date

    func testGreetsByThePreferredNameForThePartOfTheDay() {
        XCTAssertEqual(CareGuide.greeting(maggie, now: at(8), calendar: cal), "Good morning, Maggie.")
        XCTAssertEqual(CareGuide.greeting(maggie, now: at(13), calendar: cal), "Good afternoon, Maggie.")
        XCTAssertEqual(CareGuide.greeting(maggie, now: at(19), calendar: cal), "Good evening, Maggie.")
        XCTAssertEqual(CareGuide.greeting(maggie, now: at(2), calendar: cal), "Hello, Maggie.")
        // No preferred name: the first word of the full name.
        XCTAssertEqual(CareGuide.greeting(CareProfile(fullName: "Arthur Penn"), now: at(9), calendar: cal), "Good morning, Arthur.")
        XCTAssertEqual(CareGuide.greeting(CareProfile(), now: at(9), calendar: cal), "Good morning.")
    }

    func testSaysTheDateAndTimeAsPeopleDo() {
        XCTAssertEqual(CareGuide.dateAndTime(at(21, 40), calendar: cal), "Today is Tuesday the 22nd of December, 2026. It is 9:40 in the evening.")
        XCTAssertEqual(CareGuide.dateAndTime(at(22, 40), calendar: cal), "Today is Tuesday the 22nd of December, 2026. It is 10:40 at night.")
        XCTAssertEqual(CareGuide.dateAndTime(at(9), calendar: cal), "Today is Tuesday the 22nd of December, 2026. It is 9 o'clock in the morning.")
        XCTAssertEqual(CareGuide.dateAndTime(at(0, 5, day: 1), calendar: cal), "Today is Tuesday the 1st of December, 2026. It is 12:05 at night.")
        XCTAssertEqual(CareGuide.ordinal(11), "11th")
        XCTAssertEqual(CareGuide.ordinal(23), "23rd")
        XCTAssertEqual(CareGuide.ordinal(102), "102nd")
    }

    // MARK: The guide

    func testTheGuideWalksThroughTheDayInOrder() {
        let events = [PlanEvent(title: "Doctor's appointment", start: at(14), end: at(14, 30))]
        let g = CareGuide.guide(maggie, now: at(8, 20), events: events, calendar: cal)
        XCTAssertEqual(g[0], "Good morning, Maggie. I am Olo, and I am here to guide you through your day.")
        XCTAssertTrue(g[1].hasPrefix("Today is Tuesday the 22nd of December, 2026."))
        XCTAssertTrue(g[2].hasPrefix("Your name is Margaret Ellis, and people call you Maggie. You live in Headingley"), g[2])
        XCTAssertEqual(g[3], "The people who love you are Sarah, your daughter; David, your husband; and Ellie, your granddaughter.")
        XCTAssertEqual(g[4], "On your calendar today: at 2 o'clock, Doctor's appointment.")
        XCTAssertTrue(g[5].hasPrefix("Things to do today: Drink a glass of water, at 11 o'clock; Call Sarah, at 5 o'clock; Feed the cat, Biscuit"), g[5])
        XCTAssertEqual(g[6], "Right now it is time for breakfast. Porridge and a cup of tea. After that, at 10:30, walk to the park with David.")
        // 08:20: the morning tablets (08:15) are due and not taken.
        XCTAssertTrue(g[7].hasPrefix("It is time for your medicine: Morning tablets, two white tablets with water."), g[7])
        XCTAssertEqual(g[8], "Your home is 14 Ash Grove, Headingley, Leeds LS6 2AA.")
        XCTAssertEqual(g[9], "If you need help, tap the big help button and I will call Sarah.")
    }

    func testAnEmptyProfileStillGreetsAndTellsTheDate() {
        let g = CareGuide.guide(CareProfile(), now: at(10), calendar: cal)
        XCTAssertEqual(g.count, 2)
        XCTAssertFalse(CareProfile().isSetUp)
    }

    func testAllTasksDoneIsPraised() {
        var p = maggie
        for t in CareGuide.tasks(p, on: at(9), calendar: cal) { p = CareGuide.setDone(p, task: t.id, done: true, on: at(9), calendar: cal) }
        XCTAssertTrue(CareGuide.guide(p, now: at(12), calendar: cal).contains("You have done everything on your list for today. Well done."))
    }

    // MARK: Routine and tasks

    func testRoutinePositionIsTheStepUnderWayAndTheNextOne() {
        let morning = CareGuide.routinePosition(maggie, now: at(10, 45), calendar: cal)
        XCTAssertEqual(morning.now?.title, "Walk to the park with David")
        XCTAssertEqual(morning.next?.title, "Lunch")
        // Before the first step: nothing under way.
        let early = CareGuide.routinePosition(maggie, now: at(6), calendar: cal)
        XCTAssertNil(early.now)
        XCTAssertEqual(early.next?.title, "Breakfast")
        // A step more than three hours old is not "now".
        let late = CareGuide.routinePosition(maggie, now: at(23, 59), calendar: cal)
        XCTAssertEqual(late.now?.title, "Get ready for bed")
        XCTAssertNil(late.next)
    }

    func testOneOffTasksBelongToTheirDayAndTicksAreKeptPerDay() {
        let p = maggie
        XCTAssertEqual(CareGuide.tasks(p, on: at(9), calendar: cal).map(\.title), ["Drink a glass of water", "Call Sarah", "Feed the cat, Biscuit"])
        // Tomorrow, the one-off call is not on the list.
        XCTAssertEqual(CareGuide.tasks(p, on: at(9, day: 23), calendar: cal).map(\.title), ["Drink a glass of water", "Feed the cat, Biscuit"])
        let water = p.tasks[0]
        let done = CareGuide.setDone(p, task: water.id, done: true, on: at(9), calendar: cal)
        XCTAssertTrue(CareGuide.isDone(done.tasks[0], on: at(20), calendar: cal))
        XCTAssertFalse(CareGuide.isDone(done.tasks[0], on: at(9, day: 23), calendar: cal))
        let undone = CareGuide.setDone(done, task: water.id, done: false, on: at(9), calendar: cal)
        XCTAssertFalse(CareGuide.isDone(undone.tasks[0], on: at(9), calendar: cal))
    }

    // MARK: Medicines

    func testADoseIsDueLaterOrTakenAndATapCountsForTheNearestDose() {
        var p = maggie
        let morning = p.medicines[0]
        XCTAssertEqual(CareGuide.doses(p, now: at(7), calendar: cal).map(\.state), [.later, .later])
        XCTAssertEqual(CareGuide.doses(p, now: at(8, 20), calendar: cal).map(\.state), [.due, .later])
        // Taken a little early (07:00 is within 90 minutes of 08:15).
        p = CareGuide.markTaken(p, medicine: morning.id, at: at(7), calendar: cal)
        XCTAssertEqual(CareGuide.doses(p, now: at(8, 20), calendar: cal).first?.state, .taken(at(7)))
        // Yesterday's tap does not count today.
        var q = maggie
        q = CareGuide.markTaken(q, medicine: morning.id, at: at(8, 30, day: 21), calendar: cal)
        XCTAssertEqual(CareGuide.doses(q, now: at(9), calendar: cal).first?.state, .due)
    }

    func testTwoDosesOfOneMedicineEachNeedTheirOwnTap() {
        let med = GuideMedicine(name: "Tablet", times: [ClockTime(hour: 8, minute: 0), ClockTime(hour: 20, minute: 0)])
        var p = CareProfile(fullName: "Ann", medicines: [med])
        p = CareGuide.markTaken(p, medicine: med.id, at: at(8, 5), calendar: cal)
        let evening = CareGuide.doses(p, now: at(20, 30), calendar: cal)
        XCTAssertEqual(evening.map(\.state), [.taken(at(8, 5)), .due])
        p = CareGuide.markTaken(p, medicine: med.id, at: at(20, 31), calendar: cal)
        XCTAssertEqual(CareGuide.doses(p, now: at(21), calendar: cal).map(\.state), [.taken(at(8, 5)), .taken(at(20, 31))])
    }

    // MARK: Questions answered on the device

    func testAnswersQuestionsAboutThePersonsOwnLife() {
        let p = maggie
        XCTAssertEqual(CareGuide.answer("What day is it?", profile: p, now: at(9), calendar: cal), "Today is Tuesday the 22nd of December, 2026.")
        XCTAssertEqual(CareGuide.answer("who is my daughter", profile: p, now: at(9), calendar: cal), "Your daughter is Sarah. She visits every Sunday afternoon.")
        XCTAssertEqual(CareGuide.answer("Where's David?", profile: p, now: at(9), calendar: cal), "David is your husband. You married in 1972. He is in the garden most mornings.")
        XCTAssertTrue(CareGuide.answer("what's my name", profile: p, now: at(9), calendar: cal)!.hasPrefix("Your name is Margaret Ellis."))
        XCTAssertEqual(CareGuide.answer("Did I take my tablets?", profile: p, now: at(9), calendar: cal),
                       "You have not taken your morning tablets yet. It was for 8:15. Your evening tablet is later, at 8 o'clock.")
        XCTAssertEqual(CareGuide.answer("What do I do now?", profile: p, now: at(10, 40), calendar: cal),
                       "Now it is time for walk to the park with David. Next, at 12:30, lunch. Still to do today: drink a glass of water.")
        XCTAssertEqual(CareGuide.answer("Take me home", profile: p, now: at(9), calendar: cal),
                       "Your home is 14 Ash Grove, Headingley, Leeds LS6 2AA. Tap \"Take me home\" and I will show you the way.")
        XCTAssertEqual(CareGuide.answer("I'm lost", profile: p, now: at(9), calendar: cal), "You are safe. I can call Sarah for you now: tap the big help button.")
    }

    func testOtherQuestionsGoToOlo() {
        XCTAssertNil(CareGuide.answer("What is the capital of Peru?", profile: maggie, now: at(9), calendar: cal))
        XCTAssertNil(CareGuide.answer("", profile: maggie, now: at(9), calendar: cal))
        // Nothing set up for this: no made-up answer.
        XCTAssertNil(CareGuide.answer("Did I take my tablets?", profile: CareProfile(fullName: "Ann"), now: at(9), calendar: cal))
        XCTAssertNil(CareGuide.answer("where do I live", profile: CareProfile(fullName: "Ann"), now: at(9), calendar: cal))
    }

    // MARK: Reminders and saving

    func testRemindersCoverRoutineMedicinesAndTimedDailyTasks() {
        let r = CareGuide.reminders(maggie)
        // 6 routine steps, 2 doses, 1 timed daily task (the one-off call is not repeated daily).
        XCTAssertEqual(r.count, 9)
        XCTAssertEqual(r.first?.time, ClockTime(hour: 8, minute: 0))
        XCTAssertEqual(r.first?.body, "Maggie, it is time for breakfast. Porridge and a cup of tea.")
        XCTAssertTrue(r.contains { $0.body == "Maggie, it is time for your medicine: Morning tablets, two white tablets with water. In the blue box by the kettle." })
        XCTAssertEqual(Set(r.map(\.id)).count, r.count, "every reminder has its own id")
    }

    func testTheProfileRoundTripsAndOldSavesStillOpen() {
        var p = maggie
        p = CareGuide.markTaken(p, medicine: p.medicines[0].id, at: at(8), calendar: cal)
        let data = p.encoded()!
        XCTAssertEqual(CareProfile.decoded(data), p)
        // A save from before readAloudOnOpen and the lock existed.
        let old = #"{"fullName":"Ann Lee","preferredName":"","aboutMe":[],"lovedOnes":[],"routine":[],"tasks":[],"medicines":[]}"#
        let decoded = CareProfile.decoded(Data(old.utf8))!
        XCTAssertEqual(decoded.callName, "Ann")
        XCTAssertTrue(decoded.lockGuide)
        XCTAssertTrue(decoded.readAloudOnOpen)
    }

    // MARK: Braille under a finger

    func testARaisedDotRisesToItsTopAndFlatPlacesFeelLikeNothing() {
        let w = 60.0, h = 90.0
        let a = Braille.Cell(dots: Braille.mask([1]), source: "a")
        let c1 = BrailleTouch.centre(of: 1, width: w, height: h)
        let top = BrailleTouch.feel(x: c1.x, y: c1.y, width: w, height: h, cell: a)
        XCTAssertEqual(top.dot, 1)
        XCTAssertEqual(top.intensity, 1.0, accuracy: 0.001)
        let r = BrailleTouch.dotSize(width: w, height: h) / 2
        let side = BrailleTouch.feel(x: c1.x + r * 0.8, y: c1.y, width: w, height: h, cell: a)
        XCTAssertLessThan(side.intensity, top.intensity)
        XCTAssertGreaterThan(side.sharpness, top.sharpness, "the rim feels crisper than the top")
        let rim = BrailleTouch.feel(x: c1.x + r * 1.1, y: c1.y, width: w, height: h, cell: a)
        XCTAssertGreaterThan(rim.intensity, 0)
        XCTAssertEqual(rim.sharpness, 1.0)
        // Dot 4 is flat in "a": the finger finds the place but feels nothing.
        let c4 = BrailleTouch.centre(of: 4, width: w, height: h)
        XCTAssertEqual(BrailleTouch.feel(x: c4.x, y: c4.y, width: w, height: h, cell: a), BrailleTouch.Feel(intensity: 0, sharpness: 0, dot: 4))
        // Between the columns: nothing at all.
        XCTAssertEqual(BrailleTouch.feel(x: w / 2, y: c1.y + r * 2, width: w, height: h, cell: a), .nothing)
    }

    func testDotCentresAreLaidOutAsOnABrailleWriter() {
        let w = 60.0, h = 90.0
        let c = (1...6).map { BrailleTouch.centre(of: $0, width: w, height: h) }
        XCTAssertLessThan(c[0].x, c[3].x)              // 1 left of 4
        XCTAssertEqual(c[0].x, c[2].x, accuracy: 0.001) // 1, 2, 3 in one column
        XCTAssertLessThan(c[0].y, c[1].y)
        XCTAssertLessThan(c[1].y, c[2].y)
        XCTAssertEqual(c[1].y, h / 2, accuracy: 0.001)  // the middle row is the cell's middle
    }

    // MARK: In the person's language

    func testTheGuideSpeaksTheDevicesLanguage() {
        let es = CareGuide.guide(maggie, now: at(8, 20), calendar: cal, language: "es-ES")
        XCTAssertEqual(es[0], "Buenos días, Maggie. Soy Olo, y estoy aquí para acompañarte durante el día.")
        XCTAssertTrue(es[1].hasPrefix("Hoy es martes, 22 de diciembre de 2026"), es[1])
        XCTAssertTrue(es[1].hasSuffix("Son las 8:20."), es[1])
        XCTAssertEqual(es[3], "Las personas que te quieren son Sarah, your daughter; David, your husband; y Ellie, your granddaughter.")
        XCTAssertTrue(es.contains("Ahora toca: Breakfast. Porridge and a cup of tea. Después, a las 10:30: Walk to the park with David."))
        let de = CareGuide.guide(maggie, now: at(19), calendar: cal, language: "de-DE")
        XCTAssertEqual(de[0], "Guten Abend, Maggie. Ich bin Olo und begleite Sie durch Ihren Tag.")
        XCTAssertTrue(de[1].contains("22. Dezember 2026"), de[1])
        XCTAssertTrue(de[1].hasSuffix("Es ist 19:00 Uhr."), de[1])
        XCTAssertEqual(CareGuide.greeting(maggie, now: at(9), calendar: cal, language: "fr-FR"), "Bonjour, Maggie.")
        XCTAssertEqual(CareGuide.greeting(maggie, now: at(9), calendar: cal, language: "pt-BR"), "Bom dia, Maggie.")
        XCTAssertEqual(CareGuide.greeting(maggie, now: at(20), calendar: cal, language: "it"), "Buonasera, Maggie.")
        // A language without its own words gets English.
        XCTAssertEqual(CareGuide.greeting(maggie, now: at(9), calendar: cal, language: "ja-JP"), "Good morning, Maggie.")
        XCTAssertEqual(CareGuide.guide(maggie, now: at(9), calendar: cal, language: "en-GB"), CareGuide.guide(maggie, now: at(9), calendar: cal))
    }

    func testRemindersInTheDevicesLanguage() {
        let r = CareGuide.reminders(maggie, language: "fr")
        XCTAssertEqual(r.first?.body, "Maggie, c'est le moment de : Breakfast. Porridge and a cup of tea.")
        let nameless = CareGuide.reminders(CareProfile(routine: [RoutineStep(time: ClockTime(hour: 8, minute: 0), title: "Breakfast")]))
        XCTAssertEqual(nameless.first?.body, "It is time for breakfast.")
    }
}


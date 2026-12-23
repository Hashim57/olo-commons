import XCTest
@testable import OloKit

final class EverydayTests: XCTestCase {
    var cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/London")!
        return c
    }()

    func at(_ hour: Int, _ minute: Int = 0, day: Int = 22) -> Date {
        cal.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
    }

    var maggie: CareProfile { CareProfile.example(today: at(9), calendar: cal) }

    // MARK: Medicine box

    func testRecognisesTheBoxAndSaysTakeThemWhenDue() {
        let r = MedicineCheck.check(text: "DONEPEZIL HYDROCHLORIDE\n5 mg film-coated tablets\n28 tablets", profile: maggie, now: at(9), calendar: cal)
        XCTAssertEqual(r.verdict, .takeNow)
        XCTAssertEqual(r.medicine?.name, "Morning tablets")
        XCTAssertEqual(r.spoken, "These are your morning tablets. It is time for them now. Take two white tablets with water. When you have taken them, tap \"I've taken it\".")
    }

    func testSaysAlreadyTakenAfterTheTap() {
        let m = maggie
        let p = CareGuide.markTaken(m, medicine: m.medicines[0].id, at: at(8, 20), calendar: cal)
        let r = MedicineCheck.check(text: "Donepezil 5mg", profile: p, now: at(11), calendar: cal)
        XCTAssertEqual(r.verdict, .alreadyTaken)
        XCTAssertEqual(r.spoken, "These are your morning tablets. You already took them today, at 8:20. Please don't take them again.")
    }

    func testSaysWaitWhenNotDueAndUsesTheSingular() {
        let r = MedicineCheck.check(text: "Amlodipine 5 mg tablets", profile: maggie, now: at(9), calendar: cal)
        XCTAssertEqual(r.verdict, .notYet)
        XCTAssertEqual(r.spoken, "This is your evening tablet. It is not due until 8 o'clock, so please wait.")
    }

    func testNeverGuessesAnUnknownBox() {
        let r = MedicineCheck.check(text: "Paracetamol 500 mg tablets", profile: maggie, now: at(9), calendar: cal)
        XCTAssertEqual(r.verdict, .unknown)
        XCTAssertNil(r.medicine)
        XCTAssertEqual(r.spoken, "I can't find this on your list of medicines. Please don't take it until you have checked with Sarah.")
        // "tablets" alone must not match "Morning tablets".
        XCTAssertEqual(MedicineCheck.check(text: "28 tablets", profile: maggie, now: at(9), calendar: cal).verdict, .unknown)
    }

    func testOldMedicinesWithoutBoxWordsStillDecode() throws {
        let json = #"{"id":"6B1C1B3A-6A4E-4C55-9B7C-1E8E2D2E6F01","name":"Warfarin","times":[{"hour":18,"minute":0}],"takenAt":[]}"#
        let m = try JSONDecoder().decode(GuideMedicine.self, from: Data(json.utf8))
        XCTAssertEqual(m.boxWords, [])
        // A telling word of the name still recognises the box.
        var p = CareProfile(fullName: "Arthur Penn", medicines: [m])
        p.helpName = "Jo"
        XCTAssertEqual(MedicineCheck.check(text: "WARFARIN 1 mg", profile: p, now: at(9), calendar: cal).medicine?.name, "Warfarin")
    }

    // MARK: Scams

    func testTheNewNumberScamIsLikely() {
        let r = ScamCheck.assess(text: "Hi Mum, this is my new number, I dropped my phone. Can you send money for a bill today? It's urgent.", profile: maggie)
        XCTAssertEqual(r.level, .likelyScam)
        XCTAssertTrue(r.spoken.hasPrefix("Maggie, this looks like a scam."))
        XCTAssertTrue(r.spoken.contains("Show it to Sarah first."))
        XCTAssertTrue(r.reasons.contains { $0.contains("new number") })
    }

    func testGiftCardsAndCodesAreLikely() {
        XCTAssertEqual(ScamCheck.assess(text: "HMRC: you owe tax. Pay with iTunes gift cards within 24 hours or face arrest.", profile: maggie).level, .likelyScam)
        XCTAssertEqual(ScamCheck.assess(text: "Your bank: please confirm your PIN and the one-time code we sent.", profile: maggie).level, .likelyScam)
    }

    func testALinkAloneIsCareful() {
        let r = ScamCheck.assess(text: "Royal Mail: your parcel is waiting. Tap here https://rm-redeliver.example to arrange delivery.", profile: maggie)
        XCTAssertGreaterThanOrEqual(r.level, .careful)
    }

    func testAnOrdinaryNoteHasNoSigns() {
        let r = ScamCheck.assess(text: "Lovely to see you on Sunday. The roses look wonderful. Love, Sarah", profile: maggie)
        XCTAssertEqual(r.level, .noSigns)
        XCTAssertEqual(r.mentions?.name, "Sarah")
        XCTAssertTrue(r.spoken.hasPrefix("I didn't find the usual signs of a scam."))
    }

    func testWordsMatchWholeWordsOnly() {
        // "spinach" must not count as "pin", nor "prizewinning" as "prize".
        XCTAssertEqual(ScamCheck.assess(text: "Spinach soup recipe from the prizewinning cafe.", profile: maggie).level, .noSigns)
    }

    // MARK: Calm evenings

    func testCalmFromFourUntilFive() {
        XCTAssertFalse(CalmMode.isCalm(maggie, now: at(15, 59), calendar: cal))
        XCTAssertTrue(CalmMode.isCalm(maggie, now: at(16), calendar: cal))
        XCTAssertTrue(CalmMode.isCalm(maggie, now: at(23), calendar: cal))
        XCTAssertTrue(CalmMode.isCalm(maggie, now: at(4, 30), calendar: cal))
        XCTAssertFalse(CalmMode.isCalm(maggie, now: at(5), calendar: cal))
        var off = maggie
        off.calmEvenings = false
        XCTAssertFalse(CalmMode.isCalm(off, now: at(20), calendar: cal))
    }

    // MARK: Family voices

    func testAVoiceNotePlaysOnceInItsHour() {
        var p = maggie
        p.voiceNotes[0].file = "sarah.m4a"
        XCTAssertNil(CareGuide.voiceNoteDue(p, now: at(8, 59), calendar: cal))
        let due = CareGuide.voiceNoteDue(p, now: at(9, 20), calendar: cal)
        XCTAssertEqual(due?.fromName, "Sarah")
        p = CareGuide.markPlayed(p, note: due!.id, at: at(9, 20), calendar: cal)
        XCTAssertNil(CareGuide.voiceNoteDue(p, now: at(9, 30), calendar: cal))
        XCTAssertNil(CareGuide.voiceNoteDue(p, now: at(10, 5), calendar: cal))
        XCTAssertNotNil(CareGuide.voiceNoteDue(p, now: at(9, 20, day: 23), calendar: cal))
        XCTAssertEqual(CareGuide.voiceReminders(p).first?.title, "Sarah left you a message")
        // Without a recording there is nothing to play or remind about.
        XCTAssertNil(CareGuide.voiceNoteDue(maggie, now: at(9, 20), calendar: cal))
        XCTAssertTrue(CareGuide.voiceReminders(maggie).isEmpty)
    }

    // MARK: Log and carer summary

    func testTopicsAreCountedNotWords() {
        XCTAssertEqual(CareGuide.topic(of: "What day is it?"), "day")
        XCTAssertEqual(CareGuide.topic(of: "did I take my tablets"), "medicine")
        XCTAssertEqual(CareGuide.topic(of: "Who is my daughter?"), "family")
        XCTAssertEqual(CareGuide.topic(of: "what do I do now"), "now")
        XCTAssertEqual(CareGuide.topic(of: "Tell me about the Romans"), "other")
    }

    func testTheCarerSummary() {
        let m = maggie
        var p = CareGuide.markTaken(m, medicine: m.medicines[0].id, at: at(8, 20), calendar: cal)
        for _ in 0..<5 { p = CareGuide.log(p, .question("What day is it?"), at: at(10), calendar: cal) }
        p = CareGuide.log(p, .question("Who is Sarah?"), at: at(11), calendar: cal)
        p = CareGuide.log(p, .help, at: at(12), calendar: cal)
        p = CareGuide.log(p, .scamCheck(warned: true), at: at(13), calendar: cal)
        let s = CareGuide.carerSummary(p, now: at(21), calendar: cal)
        XCTAssertTrue(s.hasPrefix("Maggie's day with Olo, Tuesday the 22nd of December, 2026:"))
        XCTAssertTrue(s.contains("Took morning tablets at 08:20."))
        XCTAssertTrue(s.contains("Has not taken evening tablet (due 20:00)."))
        XCTAssertTrue(s.contains("Asked Olo 6 questions, most often about what day it is (5 times)."))
        XCTAssertTrue(s.contains("Pressed Help once."))
        XCTAssertTrue(s.contains("Olo warned about a possible scam once."))
        XCTAssertFalse(s.contains("Who is Sarah"), "the words of a question never go in the summary")
    }

    func testTheLogKeepsFourteenDays() {
        var p = maggie
        for d in 1...20 { p = CareGuide.log(p, .help, at: at(10, day: d), calendar: cal) }
        XCTAssertEqual(p.log.count, 14)
        XCTAssertNil(p.log[CareGuide.dayKey(at(10, day: 1), calendar: cal)])
    }

    // MARK: Taps, glance, coding

    func testTheHourInTaps() {
        XCTAssertEqual(TimeTaps.pattern(at(15, 40), calendar: cal).hours, 3)
        XCTAssertEqual(TimeTaps.pattern(at(15, 40), calendar: cal).quarters, 2)
        XCTAssertEqual(TimeTaps.pattern(at(0, 5), calendar: cal).hours, 12)
    }

    func testTheGlanceForTheLockScreen() {
        let g = GuideGlance.of(maggie, now: at(9), calendar: cal)
        XCTAssertEqual(g.name, "Maggie")
        XCTAssertEqual(g.nowTitle, "Breakfast")
        XCTAssertEqual(g.line, "Now: Breakfast. Next: Walk to the park with David at 10:30")
        XCTAssertEqual(g.dueMedicines, ["Morning tablets"])
    }

    func testNewFieldsRoundTripAndOldProfilesOpen() throws {
        let p = maggie
        XCTAssertEqual(CareProfile.decoded(p.encoded()!), p)
        let old = CareProfile.decoded(Data(#"{"fullName":"Arthur Penn","preferredName":"Arthur"}"#.utf8))!
        XCTAssertTrue(old.calmEvenings)
        XCTAssertEqual(old.calmFrom, ClockTime(hour: 16, minute: 0))
        XCTAssertFalse(old.shareSummary)
        XCTAssertTrue(old.siriAnswers)
        XCTAssertTrue(old.stories.isEmpty)
    }
}

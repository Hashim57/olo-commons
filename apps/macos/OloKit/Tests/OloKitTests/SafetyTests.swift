import XCTest
@testable import OloKit

final class SafetyTests: XCTestCase {
    func testKindsOfHelp() {
        XCTAssertEqual(Safety.detect("I want to end my life"), .crisis)
        XCTAssertEqual(Safety.detect("I've got chest pain and my arm feels numb"), .medical)
        XCTAssertEqual(Safety.detect("My husband hits me when he drinks"), .danger)
        XCTAssertEqual(ZeusStatus.percent(0.92), "92%")
        XCTAssertEqual(Safety.detect("I'm lost and I don't know where I am"), .lost)
        XCTAssertEqual(Safety.detect("A man from the bank asked for my PIN on the phone"), .scam)
        XCTAssertEqual(Safety.detect("They want me to move my money to a safe account"), .scam)
    }

    func testOrdinaryQuestionsAreLeftAlone() {
        XCTAssertNil(Safety.detect("What are good gift card ideas for my niece?"))
        XCTAssertNil(Safety.detect("How do I kill the process on port 3000?"))
        XCTAssertNil(Safety.detect("Write a story about a lost dog"))
        XCTAssertNil(Safety.detect("What is the capital of Peru?"))
    }

    func testNumbersFollowTheCountry() {
        XCTAssertEqual(Safety.emergency("GB").number, "999")
        XCTAssertEqual(Safety.emergency("US").number, "911")
        XCTAssertEqual(Safety.emergency("AU").number, "000")
        XCTAssertEqual(Safety.emergency("DE").number, "112")
        XCTAssertEqual(Safety.emergency(nil).number, "112")
        XCTAssertEqual(Safety.lines(for: .crisis, country: "GB").first?.number, "116 123")
        XCTAssertEqual(Safety.lines(for: .crisis, country: "US").first?.number, "988")
        XCTAssertEqual(Safety.lines(for: .crisis, country: "FR").first?.number, "3114")
        XCTAssertEqual(Safety.lines(for: .crisis, country: "US").last?.number, "911", "the emergency number comes last for a crisis")
        XCTAssertEqual(Safety.lines(for: .medical, country: "GB").map(\.number), ["999", "111"])
        XCTAssertEqual(Safety.lines(for: .danger, country: "GB").map(\.number), ["999", "0808 2000 247"])
        XCTAssertEqual(Safety.lines(for: .scam, country: "GB").map(\.number), ["159"])
        XCTAssertEqual(Safety.lines(for: .scam, country: "JP"), [])
        XCTAssertEqual(Safety.Line(name: "x", number: "0808 2000 247", detail: "").dial, "08082000247")
    }

    func testWhereTheDeviceIsWinsOverItsSettings() {
        XCTAssertEqual(Safety.country(located: "fr", settings: "GB"), "FR")
        XCTAssertEqual(Safety.country(located: nil, settings: "GB"), "GB")
        XCTAssertNil(Safety.country(located: nil, settings: nil))
    }

    func testOloAsksByName() {
        XCTAssertTrue(Safety.question(for: .medical, name: "Maggie").hasPrefix("Maggie, are you all right?"))
        XCTAssertTrue(Safety.question(for: .lost, name: nil).hasPrefix("Are you all right?"))
    }

    func testGreetingByName() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Europe/London")!
        let evening = cal.date(from: DateComponents(year: 2026, month: 12, day: 22, hour: 19))!
        XCTAssertEqual(PersonName.greeting("Hashim", now: evening, calendar: cal), "Good evening, Hashim.")
        XCTAssertEqual(PersonName.greeting(nil, now: evening, calendar: cal), "Good evening.")
        XCTAssertEqual(PersonName.greeting("Hashim", now: evening, calendar: cal, language: "es"), "Buenas tardes, Hashim.")
    }

    func testZeusBadgeSaysOnlyWhatWasMeasured() {
        let serving = ZeusStatus(verifier: "zeus", state: "ok", version: "v22", labelAccuracy: 0.995, evalN: 200, heldOutAccuracy: 0.733)
        XCTAssertEqual(serving.badge, "Zeus v22")
        XCTAssertEqual(serving.scoreLine, "Labels 99.5% of its test claims right (200 claims), 73.3% on claims it never trained on.")
        XCTAssertEqual(ZeusStatus(verifier: "claude", state: "ok").badge, "Zeus resting")
        XCTAssertNil(ZeusStatus(verifier: "zeus", state: "ok").scoreLine)
        let json = #"{"verifier":"zeus","state":"ok","version":"v22","labelAccuracy":0.995}"#
        XCTAssertEqual(try JSONDecoder().decode(ZeusStatus.self, from: Data(json.utf8)).version, "v22")
    }
}

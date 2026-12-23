import XCTest
@testable import OloKit

final class CarerLinkTests: XCTestCase {
    // The same vector as the web's carerSeal.test.ts: key bytes 0..31, nonce bytes 100..111.
    let key = "AAECAwQFBgcICQoLDA0ODxAREhMUFRYXGBkaGxwdHh8"
    let token = "__79_Pv6-fj39vX08_Lx8O_u7ezr6uno5-bl5OPi4eA"
    let box = "ZGVmZ2hpamtsbW5vMzmoREPYerxQAzKN+F9IsCOlYWPuTo5/RwvnMhtji++dNOKUj7F1"

    var cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/London")!
        return c
    }()
    func at(_ hour: Int, _ minute: Int = 0) -> Date {
        cal.date(from: DateComponents(year: 2026, month: 12, day: 22, hour: hour, minute: minute))!
    }

    func testSealsExactlyAsTheWebDoes() throws {
        let nonce = Data((0..<12).map { UInt8($0 + 100) })
        XCTAssertEqual(try CarerSeal.seal(Data(#"{"v":1,"name":"Maggie"}"#.utf8), key: key, nonce: nonce), box)
    }

    func testOpensTheWebsBoxAndRefusesAChangedOne() {
        XCTAssertEqual(CarerSeal.open(box, key: key).map { String(decoding: $0, as: UTF8.self) }, #"{"v":1,"name":"Maggie"}"#)
        var changed = Array(box)
        changed[20] = changed[20] == "A" ? "B" : "A"
        XCTAssertNil(CarerSeal.open(String(changed), key: key))
        XCTAssertNil(CarerSeal.open(box, key: CarerSecret.new().key))
    }

    func testTheInviteInEveryForm() {
        let s = CarerSecret(token: token, key: key)
        XCTAssertEqual(s.inviteURL.absoluteString, "https://helius-olo.io/carer#v1.\(token).\(key)")
        XCTAssertEqual(CarerSecret.parse(s.inviteURL.absoluteString), s)
        XCTAssertEqual(CarerSecret.parse(s.appURL.absoluteString), s)
        XCTAssertEqual(CarerSecret.parse("  v1.\(token).\(key)\n"), s)
        XCTAssertNil(CarerSecret.parse("https://helius-olo.io/carer#v1.short.key"))
        let fresh = CarerSecret.new()
        XCTAssertEqual(fresh.token.count, 43)
        XCTAssertEqual(fresh.key.count, 43)
        XCTAssertNotEqual(fresh.token, fresh.key)
    }

    func testTheStateHoldsCountsAndTicksOnly() throws {
        let m = CareProfile.example(today: at(9), calendar: cal)
        var p = CareGuide.markTaken(m, medicine: m.medicines[0].id, at: at(8, 20), calendar: cal)
        p = CareGuide.log(p, .question("What day is it?"), at: at(9), calendar: cal)
        p = CareGuide.log(p, .question("What day is it?"), at: at(9), calendar: cal)
        let s = CarerState.of(p, now: at(9, 30), calendar: cal)
        XCTAssertEqual(s.name, "Maggie")
        XCTAssertEqual(s.now, "Breakfast")
        XCTAssertEqual(s.doses.first?.state, "taken")
        XCTAssertEqual(s.doses.first?.at, "08:20")
        XCTAssertEqual(s.questions, 2)
        XCTAssertEqual(s.topTopic, "what day it is")
        // Sealed and opened again, and nothing private in it.
        let sealed = try CarerSeal.seal(s, key: key)
        XCTAssertEqual(CarerSeal.open(sealed, key: key, as: CarerState.self), s)
        let json = String(decoding: try JSONEncoder().encode(s), as: UTF8.self)
        XCTAssertFalse(json.contains("Ash Grove"))
        XCTAssertFalse(json.contains("blue box"))
    }

    func testAnOverdueDoseIsAnAlertOnce() {
        let p = CareProfile.example(today: at(9), calendar: cal)
        XCTAssertTrue(CarerEvent.overdue(p, now: at(9, 0), calendar: cal).isEmpty)
        let late = CarerEvent.overdue(p, now: at(9, 20), calendar: cal)
        XCTAssertEqual(late.count, 1)
        XCTAssertTrue(late[0].event.isAlert)
        XCTAssertEqual(late[0].event.text, "Maggie has not taken morning tablets, due at 08:15.")
        XCTAssertEqual(CarerEvent.overdue(p, now: at(9, 40), calendar: cal).first?.key, late[0].key)
        XCTAssertFalse(CarerEvent.home(p, at: at(9)).isAlert)
        XCTAssertTrue(CarerEvent.help(p, at: at(9)).isAlert)
    }
}

import XCTest
@testable import OloKit

final class OrganisePairTasksTests: XCTestCase {
    func testTheOrganiseSummary() throws {
        let json = #"{"batchId":"b1","moves":[{"conversationId":1,"title":"Fix the bug","toFolder":"Code","toProjectId":null,"reason":"about code"},{"conversationId":2,"title":"Flights","toFolder":"Travel","reason":"about travel"},{"conversationId":3,"title":"Zeus numbers","toProjectId":7,"toProjectName":"Zeus","reason":"matches the project Zeus"}]}"#
        let r = try JSONDecoder().decode(OrganiseResult.self, from: Data(json.utf8))
        XCTAssertEqual(r.summary, "Olo filed 3 conversations into Code, Travel and Zeus.")
        XCTAssertEqual(OrganiseResult(batchId: nil, moves: []).summary, "Everything is already in its place.")
    }

    func testATaskFromTheServer() throws {
        let json = #"{"id":4,"kind":"find","request":"tax 2025","state":"waiting","result":null,"device":"Hashim's MacBook Pro","createdAt":"2026-12-23T04:00:00Z","updatedAt":"2026-12-23T04:00:05Z","description":"Find files about \"tax 2025\" in the folders you chose on this Mac."}"#
        let t = try JSONDecoder().decode(DeviceTask.self, from: Data(json.utf8))
        XCTAssertEqual(t.kind, .find)
        XCTAssertTrue(t.isOpen)
        XCTAssertEqual(t.stateLine, "Waiting for you to press Allow on the Mac")
    }

    func testFilesMatchByNameFirst() {
        let terms = MacTaskWork.terms("When does my car insurance renew?")
        XCTAssertEqual(terms, ["car", "insurance", "renew"])
        XCTAssertGreaterThan(MacTaskWork.score(name: "Car insurance 2026.pdf", text: nil, terms: terms),
                             MacTaskWork.score(name: "Notes.txt", text: "the car insurance renews in March", terms: terms))
        XCTAssertEqual(MacTaskWork.score(name: "Recipes.txt", text: "soup", terms: terms), 0)
    }

    func testOnlyWebAddressesOpen() {
        XCTAssertNotNil(MacTaskWork.safeURL("https://helius-olo.io/carer"))
        XCTAssertNil(MacTaskWork.safeURL("file:///etc/hosts"))
        XCTAssertNil(MacTaskWork.safeURL("javascript:alert(1)"))
        XCTAssertNil(MacTaskWork.safeURL("x-apple.systempreferences:"))
    }

    func testWrittenFilesGetSafeNames() {
        XCTAssertEqual(MacTaskWork.fileName(for: "A thank you letter to Sarah, for the flowers!"), "A thank you letter to Sarah for the flowers.md")
        XCTAssertEqual(MacTaskWork.fileName(for: "../../etc/passwd"), "etcpasswd.md")
        XCTAssertEqual(MacTaskWork.fileName(for: "???"), "Olo document.md")
    }

    func testAPairFromTheServer() throws {
        let json = #"{"id":1,"partnerName":"Alex","myName":"Sam","iShare":true,"theyShare":false,"projectId":3,"conversationId":9,"createdAt":"2026-12-23T04:00:00Z"}"#
        let p = try JSONDecoder().decode(OloPair.self, from: Data(json.utf8))
        XCTAssertEqual(p.partnerName, "Alex")
        XCTAssertEqual(p.conversationId, 9)
    }
}

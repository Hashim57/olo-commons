import XCTest
@testable import OloKit

final class TogetherTests: XCTestCase {
    func testInviteLinksAndCodes() {
        XCTAssertEqual(JoinInvite.parse(URL(string: "olo://join?circle=abc123def456")!), .circle("abc123def456"))
        XCTAssertEqual(JoinInvite.parse(URL(string: "https://helius-olo.io/join?together=abc123def456")!), .together("abc123def456"))
        XCTAssertNil(JoinInvite.parse(URL(string: "https://example.com/join?circle=abc123def456")!))
        XCTAssertNil(JoinInvite.parse(URL(string: "olo://ask?q=hi")!))
        XCTAssertNil(JoinInvite.parse(URL(string: "olo://join?circle=short")!))
        XCTAssertEqual(JoinInvite.code(from: "  abc123def456  "), "abc123def456")
        XCTAssertEqual(JoinInvite.code(from: "https://helius-olo.io/join?circle=abc123def456"), "abc123def456")
        XCTAssertNil(JoinInvite.code(from: "nope"))
    }

    func testCircleInfoDecodesAndSaysTheAllowance() throws {
        let json = """
        {"available":true,"canCreate":true,"messageLimit":5000,"messagesRemaining":4210,
         "circle":{"id":"c1","name":"My circle","role":"owner","ownerEmail":"a@example.com","maxMembers":4,
           "members":[{"userId":"acct_a","email":"a@example.com","joinedAt":"","messagesLast30Days":12,"isYou":true},
                      {"userId":"acct_b","email":"b@example.com","joinedAt":"2026-12-11","messagesLast30Days":3,"isYou":false}]}}
        """
        let info = try JSONDecoder().decode(CircleInfo.self, from: Data(json.utf8))
        XCTAssertTrue(info.canCreate)
        XCTAssertEqual(info.circle?.others, 1)
        XCTAssertEqual(info.circle?.isOwner, true)
        XCTAssertEqual(info.circle?.members.first?.label, "You")
        XCTAssertEqual(info.allowanceLine, "4,210 of 5,000 messages left this period, shared by 2 people.")
        let none = try JSONDecoder().decode(CircleInfo.self, from: Data(#"{"available":true,"canCreate":false,"circle":null,"messageLimit":null,"messagesRemaining":null}"#.utf8))
        XCTAssertNil(none.circle)
        XCTAssertNil(none.allowanceLine)
    }

    func testSharedMessagesCarryTheWritersName() throws {
        let json = #"[{"id":1,"conversationId":9,"role":"user","content":"Make it blue","createdAt":"","author":"sam"},{"id":2,"conversationId":9,"role":"assistant","content":"Done.","createdAt":"","author":null}]"#
        let messages = try JSONDecoder().decode([Message].self, from: Data(json.utf8))
        XCTAssertEqual(messages[0].author, "sam")
        XCTAssertNil(messages[1].author)
    }

    func testInviteMessageAndPledgeWording() {
        let link = InviteLink(code: "abc123def456", link: "https://helius-olo.io/join?circle=abc123def456", expiresAt: "")
        XCTAssertTrue(link.message(circle: true).contains("Share your plan"))
        XCTAssertTrue(FoundationPledge.line.contains("10% of what Helius receives"))
        XCTAssertEqual(FoundationPledge.url.absoluteString, "https://helius-olo.io/impact")
    }
}

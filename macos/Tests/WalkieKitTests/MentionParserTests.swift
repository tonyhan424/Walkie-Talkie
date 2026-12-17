import XCTest
@testable import WalkieKit

final class MentionParserTests: XCTestCase {
    let members = [
        Member(userId: "u1", displayName: "Ana Lima"),
        Member(userId: "u2", displayName: "Ben"),
        Member(userId: "u3", displayName: "Bea"),
    ]

    func testActiveQuery() {
        XCTAssertEqual(MentionParser.activeQuery(in: "hey @an"), "an")
        XCTAssertEqual(MentionParser.activeQuery(in: "@"), "")
        XCTAssertNil(MentionParser.activeQuery(in: "hey @ana "))
        XCTAssertNil(MentionParser.activeQuery(in: "mail me@x.com"))
    }

    func testSuggestionsAndCompletion() {
        XCTAssertEqual(MentionParser.suggestions(for: "b", among: members).map(\.userId), ["u2", "u3"])
        XCTAssertEqual(MentionParser.complete("ping @an", with: members[0]), "ping @AnaLima ")
    }

    func testResolve() {
        XCTAssertEqual(MentionParser.resolve("@analima, @BEN and @ben again @nobody", members: members), ["u1", "u2"])
    }
}

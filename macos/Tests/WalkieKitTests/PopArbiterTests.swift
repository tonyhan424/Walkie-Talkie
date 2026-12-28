import XCTest
@testable import WalkieKit

final class PopArbiterTests: XCTestCase {
    private func msg(_ id: String, mentions: [String] = [], kind: MessageKind = .normal) -> ChatMessage {
        ChatMessage(id: id, roomId: "room_1", kind: kind, senderId: "usr_other", senderName: "Ana", text: id, mentions: mentions)
    }

    func testNormalMessagesTakeTurns() {
        var a = PopArbiter()
        XCTAssertTrue(a.offer(.forMessage(msg("m1"), selfId: "me")))
        XCTAssertFalse(a.offer(.forMessage(msg("m2"), selfId: "me")))
        XCTAssertEqual(a.current?.id, "m1")
        XCTAssertTrue(a.dismissCurrent())
        XCTAssertEqual(a.current?.id, "m2")
    }

    func testOnlyTheNewestMessagesWaitButMentionsAlwaysDo() {
        var a = PopArbiter()
        a.offer(.forMessage(msg("shown"), selfId: "me"))
        for i in 0..<12 { a.offer(.forMessage(msg("m\(i)"), selfId: "me")) }
        a.offer(.forMessage(msg("hey", mentions: ["me"]), selfId: "me"))
        XCTAssertEqual(a.queue.map(\.id), ["hey"] + (2..<12).map { "m\($0)" })
    }

    func testMentionIsProtectedFromNormalMessages() {
        var a = PopArbiter()
        a.offer(.forMessage(msg("m1", mentions: ["me"]), selfId: "me"))
        XCTAssertEqual(a.current?.priority, .mention)
        XCTAssertFalse(a.offer(.forMessage(msg("m2"), selfId: "me")))
        XCTAssertEqual(a.current?.id, "m1")
        XCTAssertEqual(a.queue.map(\.id), ["m2"])
    }

    func testConfirmationStaysPinnedAndQueuesProtectedPops() {
        var a = PopArbiter()
        let c = PendingConfirmation(message: msg("c1", kind: .confirmation), expectedUserIds: ["me"])
        a.offer(.forConfirmation(c))
        XCTAssertFalse(a.current!.fades)
        a.offer(.forMessage(msg("m2"), selfId: "me"))
        a.offer(.forMessage(msg("m1", mentions: ["me"]), selfId: "me"))
        XCTAssertEqual(a.current?.id, "c1")
        XCTAssertEqual(a.queue.map(\.id), ["m1", "m2"], "the mention goes first")
        XCTAssertTrue(a.remove(id: "c1"))
        XCTAssertEqual(a.current?.id, "m1")
    }

    func testDuplicateOffersAreIgnored() {
        var a = PopArbiter()
        let c = PendingConfirmation(message: msg("c1", kind: .confirmation), expectedUserIds: ["me"])
        a.offer(.forConfirmation(c))
        XCTAssertFalse(a.offer(.forConfirmation(c)))
        XCTAssertTrue(a.queue.isEmpty)
    }

    func testFadeTimerPausesAndResumes() {
        let t0 = Date(timeIntervalSince1970: 1000)
        var f = FadeTimer(duration: 6, startingAt: t0)
        XCTAssertEqual(f.remaining(at: t0.addingTimeInterval(2)), 4, accuracy: 0.001)
        f.pause(at: t0.addingTimeInterval(2))
        XCTAssertEqual(f.remaining(at: t0.addingTimeInterval(10)), 4, accuracy: 0.001)
        f.resume(at: t0.addingTimeInterval(10))
        XCTAssertEqual(f.remaining(at: t0.addingTimeInterval(13)), 1, accuracy: 0.001)
        XCTAssertEqual(f.progress(at: t0.addingTimeInterval(13)), 1.0 / 6.0, accuracy: 0.001)
    }
}

import XCTest
@testable import WalkieKit

final class PopArbiterTests: XCTestCase {
    private func msg(_ id: String, mentions: [String] = [], kind: MessageKind = .normal) -> ChatMessage {
        ChatMessage(id: id, roomId: "room_1", kind: kind, senderId: "usr_other", senderName: "Ana", text: id, mentions: mentions)
    }

    func testNormalSwapsNormal() {
        var a = PopArbiter()
        XCTAssertTrue(a.offer(.forMessage(msg("m1"), selfId: "me")))
        XCTAssertTrue(a.offer(.forMessage(msg("m2"), selfId: "me")))
        XCTAssertEqual(a.current?.id, "m2")
        XCTAssertTrue(a.queue.isEmpty)
    }

    func testMentionIsProtectedFromNormalMessages() {
        var a = PopArbiter()
        a.offer(.forMessage(msg("m1", mentions: ["me"]), selfId: "me"))
        XCTAssertEqual(a.current?.priority, .mention)
        XCTAssertFalse(a.offer(.forMessage(msg("m2"), selfId: "me")))
        XCTAssertEqual(a.current?.id, "m1")
        XCTAssertTrue(a.queue.isEmpty, "ambient pops are dropped, not queued")
    }

    func testConfirmationStaysPinnedAndQueuesProtectedPops() {
        var a = PopArbiter()
        let c = PendingConfirmation(message: msg("c1", kind: .confirmation), expectedUserIds: ["me"])
        a.offer(.forConfirmation(c))
        XCTAssertFalse(a.current!.fades)
        a.offer(.forMessage(msg("m1", mentions: ["me"]), selfId: "me"))
        a.offer(.forMessage(msg("m2"), selfId: "me"))
        XCTAssertEqual(a.current?.id, "c1")
        XCTAssertEqual(a.queue.map(\.id), ["m1"])
        XCTAssertTrue(a.remove(id: "c1"))
        XCTAssertEqual(a.current?.id, "m1")
    }

    func testNormalIsReplacedByMention() {
        var a = PopArbiter()
        a.offer(.forMessage(msg("m1"), selfId: "me"))
        XCTAssertTrue(a.offer(.forMessage(msg("m2", mentions: ["me"]), selfId: "me")))
        XCTAssertEqual(a.current?.id, "m2")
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

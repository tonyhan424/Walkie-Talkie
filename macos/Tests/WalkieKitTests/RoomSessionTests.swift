import XCTest
@testable import WalkieKit

@MainActor
final class MockTransport: RoomTransport {
    var onEvent: ((TransportEvent) -> Void)?
    var state: TransportState = .idle
    var sent: [ClientEvent] = []

    func connect() { state = .connected; onEvent?(.stateChanged(.connected)) }
    func disconnect() { state = .idle; onEvent?(.stateChanged(.idle)) }
    func send(_ event: ClientEvent) { sent.append(event) }
    func deliver(_ e: ServerEvent) { onEvent?(.received(e)) }
}

@MainActor
final class StubAuth: AuthProvider {
    let providerID = "anonymous"
    func credentials(displayName: String) async throws -> AuthCredentials {
        AuthCredentials(provider: providerID, userId: "me", displayName: displayName)
    }
}

@MainActor
final class RoomSessionTests: XCTestCase {
    var transport: MockTransport!
    var session: RoomSession!

    override func setUp() async throws {
        transport = MockTransport()
        session = RoomSession(transport: transport, auth: StubAuth(), fadeDuration: { 0.2 }, undoWindow: 0.2)
        session.connect()
        let me = Member(userId: "me", displayName: "Me")
        let ben = Member(userId: "ben", displayName: "Ben")
        transport.deliver(.roomJoined(RoomSnapshot(
            room: RoomInfo(roomId: "room_1", roomCode: "ABC234"), selfMember: me, members: [me, ben],
            confirmations: [], threads: [], limits: RoomLimits(maxMessageChars: 10),
            serverTime: Date())))
    }

    private func message(_ id: String, kind: MessageKind = .normal, mentions: [String] = []) -> ChatMessage {
        ChatMessage(id: id, roomId: "room_1", kind: kind, senderId: "ben", senderName: "Ben", text: "hi", mentions: mentions)
    }

    func testSendEnforcesCapAndAllowsBackToBackMessages() async {
        XCTAssertEqual(session.send("this is too long"), .tooLong(limit: 10))
        XCTAssertEqual(session.send("   "), .empty)
        XCTAssertEqual(session.send("hey @ben"), .sent)
        guard case let .sendMessage(_, text, confirm, mentions)? = transport.sent.last else { return XCTFail() }
        XCTAssertEqual(text, "hey @ben")
        XCTAssertFalse(confirm)
        XCTAssertEqual(mentions, ["ben"])
        XCTAssertEqual(session.send("again"), .sent)
    }

    func testNormalPopFadesAndHoverPauses() async throws {
        transport.deliver(.message(message("m1")))
        XCTAssertEqual(session.activePop?.id, "m1")
        session.setPopHovered(true)
        try await Task.sleep(for: .milliseconds(350))
        XCTAssertEqual(session.activePop?.id, "m1", "hover pauses the fade")
        session.setPopHovered(false)
        try await Task.sleep(for: .milliseconds(350))
        XCTAssertNil(session.activePop)
    }

    func testConfirmationPinsUntilConfirmed() async throws {
        transport.deliver(.message(message("c1", kind: .confirmation)))
        transport.deliver(.message(message("m2")))
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertEqual(session.activePop?.id, "c1")
        XCTAssertEqual(session.confirmations.count, 1)
        XCTAssertEqual(session.summonAction, .confirm("c1"))
        session.confirm("c1")
        XCTAssertEqual(transport.sent.last, .confirmMessage(messageId: "c1"))

        // The card says "Confirmed" for a moment, even if the relay resolves it first.
        transport.deliver(.confirmationResolved("c1"))
        XCTAssertEqual(session.activePop?.id, "c1")
        XCTAssertEqual(session.confirmedPopId, "c1")
        // A message landing in that moment waits its turn instead of being dropped.
        transport.deliver(.message(message("m3")))
        try await Task.sleep(for: .milliseconds(280))
        XCTAssertNil(session.confirmedPopId)
        XCTAssertEqual(session.activePop?.id, "m3")
    }

    func testSummonComposesRepliesOrConfirms() async {
        XCTAssertEqual(session.summonAction, .compose)
        transport.deliver(.message(message("s1", kind: .system)))
        XCTAssertEqual(session.summonAction, .compose, "system notes cannot be replied to")
        let m = message("m1")
        transport.deliver(.message(m))
        XCTAssertEqual(session.summonAction, .reply(.message(m)))
        session.isSuppressed = true
        XCTAssertEqual(session.summonAction, .compose, "locked in: nothing visible to answer")
    }

    func testReplyHoldsThePopAndGrowsTheConversation() async throws {
        let m = message("m1")
        transport.deliver(.message(m))
        session.beginReply(to: .message(m))
        transport.deliver(.message(message("m2")))
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertEqual(session.activePop?.id, "m1", "no fade and no swap while replying")

        XCTAssertEqual(session.send("yep", replyTo: .message(m)), .sent)
        session.endReply(sent: true)
        let mine = ThreadReply(id: "r1", senderId: "me", senderName: "Me", text: "yep")
        let ben = ThreadReply(id: "r2", senderId: "ben", senderName: "Ben", text: "great")
        var thread = MiniThread(id: "t1", roomId: "room_1", root: m, replies: [mine], createdBy: "me")
        transport.deliver(.threadUpdated(ThreadChange(thread: thread, reason: .created, reply: mine)))
        XCTAssertEqual(session.activePop?.id, "m1", "same card, so it grows in place")
        XCTAssertEqual(session.activePop?.lines.map(\.text), ["hi", "yep"])

        thread.replies.append(ben)
        transport.deliver(.threadUpdated(ThreadChange(thread: thread, reason: .reply, reply: ben)))
        XCTAssertEqual(session.activePop?.lines.map(\.text), ["hi", "yep", "great"])
        XCTAssertEqual(session.summonAction, .reply(.thread(id: "t1", root: m)))

        try await Task.sleep(for: .milliseconds(280))
        XCTAssertEqual(session.activePop?.id, "m2", "the message that waited shows next")
    }

    func testConfirmationInAThreadPinsWithItsContext() async {
        let root = message("m1")
        let ask = ThreadReply(id: "r1", senderId: "ben", senderName: "Ben", text: "ok?", requiresConfirmation: true)
        let thread = MiniThread(id: "t1", roomId: "room_1", root: root, replies: [ask], createdBy: "ben")
        transport.deliver(.threadUpdated(ThreadChange(thread: thread, reason: .created, reply: ask)))
        XCTAssertNil(session.activePop, "the pinned card comes with the confirmation itself")
        transport.deliver(.message(ChatMessage(id: "r1", roomId: "room_1", kind: .confirmation, senderId: "ben",
                                               senderName: "Ben", text: "ok?", threadId: "t1")))
        XCTAssertEqual(session.activePop?.lines.map(\.text), ["hi", "ok?"])
        XCTAssertEqual(session.activePop?.replyTarget, .thread(id: "t1", root: root))
        XCTAssertEqual(session.summonAction, .confirm("r1"))

        transport.deliver(.threadClosed(threadId: "t1", closedBy: "ben"))
        XCTAssertEqual(session.summonAction, .confirm("r1"), "closing the thread keeps the ask")
        XCTAssertEqual(session.activePop?.lines.map(\.text), ["ok?"])
    }

    func testConfirmThenReplyOpensAThread() async throws {
        let ask = message("c1", kind: .confirmation)
        transport.deliver(.message(ask))
        session.confirm("c1")
        transport.deliver(.confirmationResolved("c1"))
        XCTAssertEqual(session.summonAction, .reply(.message(ask)))
        session.beginReply(to: .message(ask))
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertEqual(session.activePop?.id, "c1", "stays up while you write")

        session.send("done", replyTo: .message(ask))
        session.endReply(sent: true)
        let mine = ThreadReply(id: "r1", senderId: "me", senderName: "Me", text: "done")
        let thread = MiniThread(id: "t1", roomId: "room_1", root: ask, replies: [mine], createdBy: "me")
        transport.deliver(.threadUpdated(ThreadChange(thread: thread, reason: .created, reply: mine)))
        XCTAssertNil(session.confirmedPopId)
        XCTAssertEqual(session.activePop?.lines.map(\.text), ["hi", "done"])
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertNil(session.activePop, "then it fades like any conversation")
    }

    func testCancelledReplyAfterConfirmingLetsTheCardFade() async throws {
        let ask = message("c1", kind: .confirmation)
        transport.deliver(.message(ask))
        session.confirm("c1")
        session.beginReply(to: .message(ask))
        session.endReply(sent: false)
        XCTAssertEqual(session.activePop?.id, "c1", "the countdown resumes, as for a normal message")
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertNil(session.activePop)
        XCTAssertNil(session.confirmedPopId)
    }

    func testConfirmedCardPausesWhileHovered() async throws {
        transport.deliver(.message(message("c1", kind: .confirmation)))
        XCTAssertNil(session.fade, "pinned until confirmed")
        session.confirm("c1")
        session.setPopHovered(true)
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertEqual(session.activePop?.id, "c1")
        session.setPopHovered(false)
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertNil(session.activePop)
    }

    func testReplyCanAskForConfirmation() async {
        session.send("ok?", requiresConfirmation: true, replyTo: .thread(id: "t1", root: message("m1")))
        guard case let .replyThread(_, threadId, _, text, confirm)? = transport.sent.last else { return XCTFail() }
        XCTAssertEqual(threadId, "t1")
        XCTAssertEqual(text, "ok?")
        XCTAssertTrue(confirm)
    }

    func testCancelledReplyLetsThePopFade() async throws {
        let m = message("m1")
        transport.deliver(.message(m))
        session.beginReply(to: .message(m))
        session.endReply(sent: false)
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertNil(session.activePop)
    }

    func testOwnReplyDoesNotReopenAFadedPop() async {
        let mine = ThreadReply(id: "r1", senderId: "me", senderName: "Me", text: "yep")
        let thread = MiniThread(id: "t1", roomId: "room_1", root: message("m1"), replies: [mine], createdBy: "me")
        transport.deliver(.threadUpdated(ThreadChange(thread: thread, reason: .created, reply: mine)))
        XCTAssertNil(session.activePop)
        XCTAssertEqual(session.visibleThreads.count, 1)
    }

    func testCloseThreadWithUndoAndCommit() async throws {
        let thread = MiniThread(id: "t1", roomId: "room_1", root: message("m1"), createdBy: "ben")
        transport.deliver(.threadUpdated(try decodeThreadChange(thread)))
        XCTAssertEqual(session.visibleThreads.count, 1)

        session.closeThread("t1")
        XCTAssertTrue(session.visibleThreads.isEmpty)
        session.undoCloseThread()
        XCTAssertEqual(session.visibleThreads.count, 1)
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertFalse(transport.sent.contains(.closeThread(threadId: "t1")))

        session.closeThread("t1")
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertTrue(transport.sent.contains(.closeThread(threadId: "t1")))
        XCTAssertTrue(session.threads.isEmpty)
    }

    func testHistoryListsNewestFirst() async {
        func at(_ s: Double) -> Date { Date(timeIntervalSince1970: s) }
        for (id, s) in [("c1", 10.0), ("c3", 30), ("c2", 20)] {
            var m = message(id, kind: .confirmation)
            m.sentAt = at(s)
            transport.deliver(.message(m))
        }
        XCTAssertEqual(session.pendingConfirmations.map(\.id), ["c3", "c2", "c1"])

        // An old thread with a fresh reply comes before a newer, quiet one.
        let reply = ThreadReply(id: "r1", senderId: "ben", senderName: "Ben", text: "yo", sentAt: at(99))
        let old = MiniThread(id: "old", roomId: "room_1", root: message("m1"), replies: [reply], createdAt: at(1), createdBy: "ben")
        let quiet = MiniThread(id: "quiet", roomId: "room_1", root: message("m2"), createdAt: at(50), createdBy: "ben")
        transport.deliver(.threadUpdated(ThreadChange(thread: quiet, reason: .created, reply: nil)))
        transport.deliver(.threadUpdated(ThreadChange(thread: old, reason: .reply, reply: reply)))
        XCTAssertEqual(session.visibleThreads.map(\.id), ["old", "quiet"])
    }

    func testClusterCollapsesAfterFourTeammates() async {
        for i in 0..<5 {
            transport.deliver(.memberJoined(Member(userId: "u\(i)", displayName: "U\(i)", lastActiveAt: Date(timeIntervalSince1970: Double(i)))))
        }
        let cluster = session.clusterTeammates()
        XCTAssertEqual(cluster.visible.count, 3)
        XCTAssertEqual(cluster.overflow, 3) // ben + 5 others = 6 teammates
    }

    private func decodeThreadChange(_ t: MiniThread) throws -> ThreadChange {
        let enc = WireCoding.makeEncoder()
        let threadJSON = String(data: try enc.encode(t), encoding: .utf8)!
        let raw = #"{"thread":\#(threadJSON),"reason":"created"}"#
        return try WireCoding.makeDecoder().decode(ThreadChange.self, from: Data(raw.utf8))
    }
}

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
            confirmations: [], threads: [], limits: RoomLimits(maxMessageChars: 10, sendCooldownMs: 10_000),
            cooldownUntil: .distantPast, serverTime: Date())))
    }

    private func message(_ id: String, kind: MessageKind = .normal, mentions: [String] = []) -> ChatMessage {
        ChatMessage(id: id, roomId: "room_1", kind: kind, senderId: "ben", senderName: "Ben", text: "hi", mentions: mentions)
    }

    func testSendEnforcesCapAndCooldown() async {
        XCTAssertEqual(session.send("this is too long"), .tooLong(limit: 10))
        XCTAssertEqual(session.send("   "), .empty)
        XCTAssertEqual(session.send("hey @ben"), .sent)
        guard case let .sendMessage(_, text, confirm, mentions)? = transport.sent.last else { return XCTFail() }
        XCTAssertEqual(text, "hey @ben")
        XCTAssertFalse(confirm)
        XCTAssertEqual(mentions, ["ben"])
        guard case .coolingDown(let left) = session.send("again") else { return XCTFail() }
        XCTAssertGreaterThan(left, 9)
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
        session.confirm("c1")
        XCTAssertNil(session.activePop)
        XCTAssertEqual(transport.sent.last, .confirmMessage(messageId: "c1"))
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

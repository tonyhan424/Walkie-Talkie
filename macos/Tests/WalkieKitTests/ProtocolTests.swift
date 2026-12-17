import XCTest
@testable import WalkieKit

final class ProtocolTests: XCTestCase {
    func testEncodesClientEnvelope() throws {
        let data = try ClientEvent.sendMessage(clientMessageId: "c1", text: "hi", requiresConfirmation: true, mentions: ["u2"]).encoded()
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(json["type"] as? String, "send_message")
        let body = try XCTUnwrap(json["data"] as? [String: Any])
        XCTAssertEqual(body["text"] as? String, "hi")
        XCTAssertEqual(body["requiresConfirmation"] as? Bool, true)
    }

    func testDecodesRoomJoined() throws {
        let raw = """
        {"type":"room_joined","data":{"room":{"roomId":"room_x","roomCode":"ABC234"},
         "self":{"userId":"u1","displayName":"Ana","presence":"active","lastActiveAt":1700000000000},
         "members":[{"userId":"u1","displayName":"Ana","presence":"active","lastActiveAt":1700000000000}],
         "confirmations":[{"message":{"id":"m1","roomId":"room_x","kind":"confirmation","senderId":"u2","senderName":"Ben","text":"ok?","mentions":[],"sentAt":1700000000000},
                           "expectedUserIds":["u1"],"confirmedUserIds":[],"createdAt":1700000000000}],
         "threads":[],"limits":{"maxMessageChars":140,"sendCooldownMs":10000},"cooldownUntil":0,"serverTime":1700000000500}}
        """
        guard case .roomJoined(let snap) = try ServerEvent.decode(Data(raw.utf8)) else { return XCTFail("wrong case") }
        XCTAssertEqual(snap.room.roomCode, "ABC234")
        XCTAssertEqual(snap.selfMember.userId, "u1")
        XCTAssertEqual(snap.confirmations.first?.message.kind, .confirmation)
        XCTAssertEqual(snap.limits.sendCooldown, 10)
    }

    func testDecodesConfirmationUpdateAndUnknown() throws {
        let raw = """
        {"type":"confirmation_updated","data":{"message":{"id":"m1","roomId":"r","kind":"confirmation","senderId":"u2","senderName":"Ben","text":"ok?","mentions":[],"sentAt":1},
         "expectedUserIds":["u1"],"confirmedUserIds":["u1"],"createdAt":1,"confirmedBy":"u1"}}
        """
        guard case .confirmationUpdated(let c) = try ServerEvent.decode(Data(raw.utf8)) else { return XCTFail("wrong case") }
        XCTAssertEqual(c.confirmedBy, "u1")
        XCTAssertEqual(c.confirmation.confirmedUserIds, ["u1"])
        XCTAssertEqual(try ServerEvent.decode(Data(#"{"type":"future_thing","data":{}}"#.utf8)), .unknown(type: "future_thing"))
    }
}

import XCTest
@testable import WalkieKit

@MainActor
final class InputBarModelTests: XCTestCase {
    func testConfirmationTogglesForMessagesAndReplies() async {
        let input = InputBarModel()
        input.prepare(reply: nil, maxChars: 140, members: [])
        input.toggleConfirmation()
        XCTAssertTrue(input.requiresConfirmation)
        input.toggleConfirmation()
        XCTAssertFalse(input.requiresConfirmation)

        let m = ChatMessage(id: "m1", roomId: "r", kind: .normal, senderId: "ben", senderName: "Ben", text: "hi")
        input.prepare(reply: .message(m), maxChars: 140, members: [])
        input.toggleConfirmation()
        XCTAssertTrue(input.requiresConfirmation)
        input.prepare(reply: nil, maxChars: 140, members: [])
        XCTAssertFalse(input.requiresConfirmation, "a different target starts fresh")
    }

    func testCapTrimsWhatWasAddedNotTheEndOfTheMessage() async {
        let input = InputBarModel()
        input.prepare(reply: nil, maxChars: 10, members: [])
        input.setText("0123456789")
        input.setText("0123456789x")
        XCTAssertEqual(input.text, "0123456789", "typing at the end is rejected")
        input.setText("01Z23456789")
        XCTAssertEqual(input.text, "0123456789", "typing in the middle keeps the ending")
        input.setText("01234567")
        input.setText("01abcd234567")
        XCTAssertEqual(input.text, "01ab234567", "a paste fills the room that is left")
        input.setText("a completely different text")
        XCTAssertEqual(input.text, "a complete")
        XCTAssertEqual(input.remainingChars, 0)
    }
}

import XCTest
@testable import WalkieKit

/// Decodes frames recorded from the real relay (server/scripts/dump-frames.js)
/// so client and server can't drift apart silently.
final class WireCompatibilityTests: XCTestCase {
    func testEveryRecordedServerFrameDecodes() throws {
        let url = try XCTUnwrap(Bundle.module.url(forResource: "server-frames", withExtension: "jsonl", subdirectory: "Fixtures"))
        let lines = try String(contentsOf: url, encoding: .utf8).split(separator: "\n")
        XCTAssertGreaterThan(lines.count, 10)
        var seen = Set<String>()
        for line in lines {
            let event = try ServerEvent.decode(Data(line.utf8))
            if case .unknown(let type) = event { XCTFail("Client does not understand server event \(type)") }
            seen.insert(String(describing: event).components(separatedBy: "(").first ?? "")
        }
        for expected in ["roomJoined", "memberJoined", "message", "sendAck", "error", "confirmationUpdated",
                         "confirmationResolved", "threadUpdated", "threadClosed", "presenceUpdate", "memberLeft", "heartbeatAck"] {
            XCTAssertTrue(seen.contains(expected), "fixture is missing \(expected)")
        }
    }
}

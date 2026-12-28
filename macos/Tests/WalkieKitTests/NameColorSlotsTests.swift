import XCTest
@testable import WalkieKit

final class NameColorSlotsTests: XCTestCase {
    func testEveryoneGetsTheirOwnColorUntilTheyRunOut() {
        let ids = (0..<NameColorSlots.count).map { "usr_\($0 * 8)" } // many of these prefer the same slot
        var slots = NameColorSlots()
        ids.forEach { slots.assign($0) }
        XCTAssertEqual(Set(ids.map(slots.slot)).count, NameColorSlots.count)

        let before = ids.map(slots.slot)
        slots.assign("usr_one_too_many")
        slots.assign(ids[0])
        XCTAssertEqual(ids.map(slots.slot), before, "colors never change once given")
        XCTAssertTrue((0..<NameColorSlots.count).contains(slots.slot(for: "usr_one_too_many")))
    }

    func testAPersonKeepsTheirColorBetweenLaunches() {
        XCTAssertEqual(NameColorSlots.preferredSlot(for: "a"), (5381 * 33 + 97) % 8)
    }
}

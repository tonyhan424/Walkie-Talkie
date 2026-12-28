import AppKit
import XCTest
@testable import WalkieKit

@MainActor
final class VerticalScrollViewTests: XCTestCase {
    func testClipViewOnlyMovesVertically() async {
        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 100, height: 100))
        let clip = VerticalClipView()
        scroll.contentView = clip
        // Wider than the window on purpose, so sideways movement would be possible.
        scroll.documentView = NSView(frame: NSRect(x: 0, y: 0, width: 300, height: 500))

        clip.scroll(to: NSPoint(x: 40, y: 60))
        XCTAssertEqual(clip.bounds.origin, NSPoint(x: 0, y: 60))
        clip.setBoundsOrigin(NSPoint(x: -40, y: 80))
        XCTAssertEqual(clip.bounds.origin, NSPoint(x: 0, y: 80))
        clip.bounds.origin = NSPoint(x: 40, y: 90)
        XCTAssertEqual(clip.bounds.origin, NSPoint(x: 0, y: 90))
        XCTAssertEqual(clip.constrainBoundsRect(NSRect(x: 40, y: 100, width: 100, height: 100)).origin, NSPoint(x: 0, y: 100))
    }
}

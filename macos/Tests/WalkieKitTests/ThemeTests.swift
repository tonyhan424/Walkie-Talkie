import SwiftUI
import XCTest
@testable import WalkieKit

final class ThemeTests: XCTestCase {
    func testEveryThemeHasAColorForEveryNameSlot() {
        for theme in ThemeRegistry.all {
            XCTAssertEqual(Set(theme.colors.nameColors).count, NameColorSlots.count, theme.name)
        }
    }
}

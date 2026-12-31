import XCTest
@testable import CosmicTile

final class ClusterOverlayTests: XCTestCase {
    @MainActor func testOverlayLetsClicksReachTheWindowsBelow() {
        let overlay = ClusterOverlay()
        XCTAssertTrue(overlay.panelIgnoresMouseEvents)
    }
}

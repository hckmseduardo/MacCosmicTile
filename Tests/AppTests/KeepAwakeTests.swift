import XCTest
@testable import CosmicTile

final class KeepAwakeTests: XCTestCase {
    @MainActor func testRelaunchRestoresTheLastChoiceAfterReleasingTheAssertion() throws {
        let suite = "KeepAwakeTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let awake = KeepAwake(defaults: defaults)
        XCTAssertFalse(awake.enabled)
        try awake.setEnabled(true)
        XCTAssertTrue(awake.enabled)
        try awake.setEnabled(true)
        try awake.release()
        XCTAssertFalse(awake.enabled)
        let reopened = KeepAwake(defaults: defaults)
        XCTAssertTrue(reopened.enabled)
        try reopened.setEnabled(false)
        XCTAssertFalse(reopened.enabled)
        XCTAssertFalse(KeepAwake(defaults: defaults).enabled)
    }
}

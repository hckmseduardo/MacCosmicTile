import AppKit
import TileCore
import XCTest
@testable import CosmicTile

final class HydrationAlertTests: XCTestCase {
    @MainActor func testAlertButtonsPersistOnlyExplicitDrinks() throws {
        let suite = "HydrationAlertTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let app = NSApplication.shared
        defaults.set(true, forKey: "reminders.waterEnabled")
        defaults.set(1, forKey: "reminders.waterMinutes")
        let key = "reminders.session.v1"
        var session = DesktopReminders()
        session.setWaterInterval(60, at: Date().timeIntervalSince1970 - 61)
        defaults.set(try JSONEncoder().encode(session), forKey: key)

        let controls = ReminderControls(defaults: defaults)
        controls.start()
        defer { controls.stop() }
        let panel = try XCTUnwrap(app.windows.first { $0.title == "Hora de beber água" })
        func buttons(in view: NSView) -> [NSButton] {
            if let button = view as? NSButton { return [button] }
            return view.subviews.flatMap { buttons(in: $0) }
        }
        let actions = buttons(in: try XCTUnwrap(panel.contentView))
        let skip = try XCTUnwrap(actions.first { $0.title == "Pular" })
        let confirm = try XCTUnwrap(actions.first { $0.title == "Já bebi" })
        XCTAssertEqual(skip.keyEquivalent, String(UnicodeScalar(27)))
        skip.performClick(nil)
        XCTAssertFalse(controls.state.waterAlert)
        XCTAssertTrue(controls.state.drinks.isEmpty)
        controls.setServing(375)
        controls.stop()

        // Restore the same pending fixture and exercise the other button on relaunch.
        defaults.set(try JSONEncoder().encode(session), forKey: key)
        controls.start()
        XCTAssertTrue(controls.state.waterAlert)
        confirm.performClick(nil)
        confirm.performClick(nil)
        let saved = try JSONDecoder().decode(DesktopReminders.self, from: XCTUnwrap(defaults.data(forKey: key)))
        XCTAssertFalse(saved.waterAlert)
        XCTAssertEqual(saved.drinks.map(\.milliliters), [375])
    }
}

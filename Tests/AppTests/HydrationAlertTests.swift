import AppKit
import TileCore
import XCTest
@testable import CosmicTile

final class HydrationAlertTests: XCTestCase {
    @MainActor func testAlertButtonsPersistOnlyExplicitDrinksAndShowTodaysTotal() throws {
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
        let actions = views(in: try XCTUnwrap(panel.contentView)).compactMap { $0 as? NSButton }
        let skip = try XCTUnwrap(actions.first { $0.title == "Pular" })
        let confirm = try XCTUnwrap(actions.first { $0.title == "Já bebi" })
        XCTAssertEqual(skip.keyEquivalent, String(UnicodeScalar(27)))
        skip.performClick(nil)
        XCTAssertFalse(controls.state.waterAlert)
        XCTAssertTrue(controls.state.drinks.isEmpty)
        controls.setServing(375)
        controls.stop()

        // Restore a pending alert with a previously logged drink on each side of midnight.
        let now = Date()
        let today = Calendar.current.startOfDay(for: now)
        let yesterday = today.addingTimeInterval(-60)
        session.setWaterInterval(nil, at: yesterday.timeIntervalSince1970)
        session.setWaterInterval(60, at: yesterday.timeIntervalSince1970 - 60)
        session.update(at: yesterday.timeIntervalSince1970)
        session.confirmWater(at: yesterday, milliliters: 500)
        session.update(at: today.timeIntervalSince1970)
        session.confirmWater(at: today, milliliters: 250)
        session.setWaterInterval(nil, at: now.timeIntervalSince1970)
        session.setWaterInterval(60, at: now.timeIntervalSince1970 - 61)
        defaults.set(try JSONEncoder().encode(session), forKey: key)
        controls.start()
        XCTAssertTrue(controls.state.waterAlert)
        confirm.performClick(nil)
        confirm.performClick(nil)
        let saved = try JSONDecoder().decode(DesktopReminders.self, from: XCTUnwrap(defaults.data(forKey: key)))
        XCTAssertFalse(saved.waterAlert)
        XCTAssertEqual(saved.drinks.map(\.milliliters), [500, 250, 375])

        let confirmation = try XCTUnwrap(app.windows.first { $0.title == "Parabéns!" })
        XCTAssertFalse(panel.isVisible)
        XCTAssertTrue(confirmation.isVisible)
        let content = views(in: try XCTUnwrap(confirmation.contentView))
        let labels = content.compactMap { ($0 as? NSTextField)?.stringValue }
        XCTAssertTrue(labels.contains("Você já bebeu 625 mL de água hoje."))
        let close = try XCTUnwrap(content.compactMap { $0 as? NSButton }.first { $0.title == "Fechar" })
        close.performClick(nil)
        XCTAssertFalse(confirmation.isVisible)
        XCTAssertEqual(controls.state.drinks, saved.drinks)
    }

    @MainActor func testConfirmationClosesAutomatically() async throws {
        let suite = "HydrationAlertTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let app = NSApplication.shared
        defaults.set(true, forKey: "reminders.waterEnabled")
        defaults.set(1, forKey: "reminders.waterMinutes")
        var session = DesktopReminders()
        session.setWaterInterval(60, at: Date().timeIntervalSince1970 - 61)
        defaults.set(try JSONEncoder().encode(session), forKey: "reminders.session.v1")

        let controls = ReminderControls(defaults: defaults)
        controls.start()
        defer { controls.stop() }
        let alert = try XCTUnwrap(app.windows.first { $0.isVisible && $0.title == "Hora de beber água" })
        let actions = views(in: try XCTUnwrap(alert.contentView)).compactMap { $0 as? NSButton }
        let confirm = try XCTUnwrap(actions.first { $0.title == "Já bebi" })
        confirm.performClick(nil)
        let confirmation = try XCTUnwrap(app.windows.first { $0.isVisible && $0.title == "Parabéns!" })

        try await Task.sleep(for: .seconds(1))
        XCTAssertTrue(confirmation.isVisible)
        let deadline = ContinuousClock.now + .seconds(7)
        while confirmation.isVisible && ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(100))
        }
        XCTAssertFalse(confirmation.isVisible)
        XCTAssertEqual(controls.state.drinks.map(\.milliliters), [250])
    }

    @MainActor private func views(in view: NSView) -> [NSView] {
        [view] + view.subviews.flatMap { views(in: $0) }
    }
}

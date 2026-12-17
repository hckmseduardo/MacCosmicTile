import AppKit
import TileCore
import XCTest
@testable import CosmicTile

final class TimerListTests: XCTestCase {
    @MainActor func testHiddenTimersShowRemainingTimeAndValidLinks() throws {
        _ = NSApplication.shared
        let list = TimerList()
        let table = try XCTUnwrap(list.scroll.documentView as? NSTableView)
        var running = ReminderTimer(id: 1, minutes: 2)
        running.name = "Leitura"
        running.hidden = true
        running.link = "https://example.com/read"
        running.toggle(at: 100)
        var paused = ReminderTimer(id: 2, minutes: 1)
        paused.link = "file:///tmp/page"
        paused.toggle(at: 100)
        paused.toggle(at: 110)

        list.refresh([running, paused], at: 115)
        XCTAssertEqual(table.numberOfRows, 2)
        let name = try XCTUnwrap(list.tableView(table, viewFor: table.tableColumns[0], row: 0) as? NSTextField)
        let link = try XCTUnwrap(list.tableView(table, viewFor: table.tableColumns[2], row: 0) as? NSButton)
        XCTAssertEqual(name.stringValue, "Leitura")
        XCTAssertEqual(link.attributedTitle.string, running.link)
        XCTAssertFalse(link.isHidden)
        let invalid = try XCTUnwrap(list.tableView(table, viewFor: table.tableColumns[2], row: 1) as? NSButton)
        XCTAssertTrue(invalid.isHidden)

        list.selectTimer(paused.id)
        for (now, expected) in [(115.0, "01:45"), (120.0, "01:40")] {
            list.refresh([running, paused], at: now)
            let runningClock = try XCTUnwrap(list.tableView(table, viewFor: table.tableColumns[1], row: 0) as? NSTextField)
            let pausedClock = try XCTUnwrap(list.tableView(table, viewFor: table.tableColumns[1], row: 1) as? NSTextField)
            XCTAssertEqual(runningClock.stringValue, expected)
            XCTAssertEqual(pausedClock.stringValue, "00:50")
            XCTAssertEqual(list.selectedID, paused.id)
        }
    }
}

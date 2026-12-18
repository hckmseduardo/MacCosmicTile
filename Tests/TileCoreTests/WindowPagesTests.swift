import CoreGraphics
import TileCore
import XCTest

final class WindowPagesTests: XCTestCase {
    private let area = CGRect(x: -1600, y: 24, width: 1600, height: 900)

    private func insert(_ id: Int, into pages: inout WindowPages) {
        pages.insert(id, focused: id - 1, previous: nil, area: area, gap: 10, manualAxis: nil)
    }

    func testOneThroughNineWindowsKeepStablePagesAndWrap() {
        var pages = WindowPages()
        for id in 1...9 {
            insert(id, into: &pages)
            XCTAssertEqual(pages.count, (id + 3) / 4)
            XCTAssertEqual(pages.current?.ids.count, min(id, 4))
        }
        let first = pages.current
        XCTAssertEqual(pages.turn(forward: false), 9)
        XCTAssertEqual(pages.current?.ids, [9])
        XCTAssertEqual(pages.turn(forward: true), first?.ids.first)
        XCTAssertEqual(pages.current, first)
        XCTAssertTrue(pages.select(7))
        XCTAssertEqual(Set(pages.current?.ids ?? []), Set(5...8))
        XCTAssertFalse(pages.select(7))
        XCTAssertFalse(pages.select(999))
    }

    func testClosingAndTransferringWindowsKeepTheOtherMonitorIndependent() {
        var left = WindowPages()
        var right = WindowPages()
        for id in 1...9 { insert(id, into: &left) }
        for id in 10...14 { insert(id, into: &right) }
        left.select(9)
        right.select(14)
        let lastRightPage = right.current

        left.remove(9)
        XCTAssertEqual(Set(left.current?.ids ?? []), Set(5...8))
        XCTAssertEqual(right.current, lastRightPage)
        left.remove(7)
        insert(7, into: &right)
        insert(7, into: &right)
        XCTAssertFalse(left.contains(7))
        XCTAssertEqual(Set(right.current?.ids ?? []), [7, 14])

        for id in 1...4 { left.remove(id) }
        XCTAssertEqual(left.active, 0)
        XCTAssertEqual(Set(left.current?.ids ?? []), [5, 6, 8])
        XCTAssertEqual(right.active, 1)
    }

    func testPageLayoutEditsSurviveSwitches() {
        var pages = WindowPages()
        for id in 1...9 { insert(id, into: &pages) }
        pages.editCurrent { $0.swapping(1, 3).rotating(2) }
        let edited = pages.current
        pages.select(5)
        pages.remove(8)
        insert(10, into: &pages)
        XCTAssertEqual(Set(pages.current?.ids ?? []), [5, 6, 7, 10])
        pages.select(1)
        XCTAssertEqual(pages.current, edited)
    }
}

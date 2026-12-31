import XCTest
import CoreGraphics
@testable import TileCore

final class FrameMotionTests: XCTestCase {
    func testDurationMatchesTheReferenceEaseWindow() {
        XCTAssertGreaterThanOrEqual(FrameMotion.duration, 0.6)
        XCTAssertLessThanOrEqual(FrameMotion.duration, 0.8)
    }

    func testEaseOutStartsFasterThanLinearAndSettlesAtTheEnd() {
        XCTAssertEqual(FrameMotion.easeOut(0), 0, accuracy: 0.0001)
        XCTAssertEqual(FrameMotion.easeOut(1), 1, accuracy: 0.0001)
        XCTAssertGreaterThan(FrameMotion.easeOut(0.5), 0.5)
        XCTAssertGreaterThan(FrameMotion.easeOut(0.25) - FrameMotion.easeOut(0), FrameMotion.easeOut(1) - FrameMotion.easeOut(0.75))
    }

    func testProgressIsCompleteImmediatelyWhenMotionIsReduced() {
        XCTAssertEqual(FrameMotion.progress(elapsed: 0, reduceMotion: true), 1)
        XCTAssertEqual(FrameMotion.progress(elapsed: 0.1, reduceMotion: false), FrameMotion.easeOut(0.1 / FrameMotion.duration), accuracy: 0.0001)
        XCTAssertEqual(FrameMotion.progress(elapsed: FrameMotion.duration, reduceMotion: false), 1, accuracy: 0.0001)
    }

    func testInterpolationMovesFromCurrentFrameToTheTileFrame() {
        let from = CGRect(x: 40, y: 80, width: 400, height: 300)
        let to = CGRect(x: 10, y: 30, width: 700, height: 500)
        XCTAssertEqual(FrameMotion.interpolate(from, to, progress: 0), from)
        XCTAssertEqual(FrameMotion.interpolate(from, to, progress: 1), to)
        let mid = FrameMotion.interpolate(from, to, progress: 0.5)
        XCTAssertEqual(mid.origin.x, 25, accuracy: 0.001)
        XCTAssertEqual(mid.origin.y, 55, accuracy: 0.001)
        XCTAssertEqual(mid.width, 550, accuracy: 0.001)
        XCTAssertEqual(mid.height, 400, accuracy: 0.001)
    }

    func testNearbyFacingWindowsProduceABridgeAcrossTheGap() {
        let left = CGRect(x: 0, y: 0, width: 400, height: 600)
        let right = CGRect(x: 410, y: 40, width: 380, height: 520)
        let bridges = ClusterChrome.bridges(frames: [left, right], maxGap: 48)
        XCTAssertEqual(bridges.count, 1)
        XCTAssertEqual(bridges[0].axis, .horizontal)
        XCTAssertEqual(bridges[0].rect.minX, 400, accuracy: 0.001)
        XCTAssertEqual(bridges[0].rect.width, 10, accuracy: 0.001)
        XCTAssertEqual(bridges[0].rect.minY, 40, accuracy: 0.001)
        XCTAssertEqual(bridges[0].rect.maxY, 560, accuracy: 0.001)
    }

    func testDistantWindowsDoNotGrowABridge() {
        let left = CGRect(x: 0, y: 0, width: 300, height: 300)
        let right = CGRect(x: 420, y: 0, width: 300, height: 300)
        XCTAssertTrue(ClusterChrome.bridges(frames: [left, right], maxGap: 48).isEmpty)
    }

    func testVerticalNeighborsBridgeAcrossTheirSharedWidth() {
        let top = CGRect(x: 20, y: 0, width: 400, height: 280)
        let bottom = CGRect(x: 40, y: 290, width: 360, height: 260)
        let bridges = ClusterChrome.bridges(frames: [top, bottom], maxGap: 48)
        XCTAssertEqual(bridges.count, 1)
        XCTAssertEqual(bridges[0].axis, .vertical)
        XCTAssertEqual(bridges[0].rect.minY, 280, accuracy: 0.001)
        XCTAssertEqual(bridges[0].rect.height, 10, accuracy: 0.001)
        XCTAssertEqual(bridges[0].rect.minX, 40, accuracy: 0.001)
        XCTAssertEqual(bridges[0].rect.maxX, 400, accuracy: 0.001)
    }

    func testFlushWindowsKeepASharedOutlineWithoutAGapBridge() {
        let left = CGRect(x: 0, y: 0, width: 400, height: 600)
        let right = CGRect(x: 400, y: 0, width: 400, height: 600)
        XCTAssertTrue(ClusterChrome.bridges(frames: [left, right], maxGap: 48).isEmpty)
        XCTAssertEqual(ClusterChrome.union(of: [left, right]), CGRect(x: 0, y: 0, width: 800, height: 600))
    }

    func testSharedOutlinePadsTheClusterUnion() {
        let frames = [
            CGRect(x: 10, y: 30, width: 500, height: 800),
            CGRect(x: 520, y: 30, width: 490, height: 395),
            CGRect(x: 520, y: 435, width: 490, height: 395)
        ]
        let outline = ClusterChrome.outline(around: frames, padding: 8)
        XCTAssertEqual(outline, CGRect(x: 2, y: 22, width: 1016, height: 816))
    }

    func testMinimizeCollapseMovesTheClusterTowardTheDockAndShrinks() {
        let cluster = CGRect(x: 100, y: 80, width: 800, height: 600)
        let dock = CGRect(x: 200, y: 900, width: 600, height: 70)
        XCTAssertEqual(MinimizeVisual.collapsed(cluster, toward: dock, progress: 0), cluster)
        let end = MinimizeVisual.collapsed(cluster, toward: dock, progress: 1)
        XCTAssertLessThan(end.width, cluster.width)
        XCTAssertLessThan(end.height, cluster.height)
        XCTAssertEqual(end.midX, dock.midX, accuracy: 1)
        XCTAssertGreaterThan(end.midY, cluster.midY)
        XCTAssertGreaterThan(MinimizeVisual.easeIn(0.5), 0)
        XCTAssertLessThan(MinimizeVisual.easeIn(0.5), 0.5)
    }
}

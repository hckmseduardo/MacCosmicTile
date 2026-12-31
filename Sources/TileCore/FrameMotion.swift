import Foundation
import CoreGraphics

/// Rectangular motion used when CosmicTile steps other apps' windows with Accessibility.
/// Managed windows stay rectangles; this only interpolates the frames the app already computes.
public enum FrameMotion {
    public static let duration: TimeInterval = 0.7

    public static func easeOut(_ t: Double) -> Double {
        let x = min(1, max(0, t))
        let inverse = 1 - x
        return 1 - inverse * inverse * inverse
    }

    public static func progress(elapsed: TimeInterval, duration: TimeInterval = FrameMotion.duration, reduceMotion: Bool) -> Double {
        if reduceMotion || duration <= 0 { return 1 }
        return easeOut(elapsed / duration)
    }

    public static func interpolate(_ from: CGRect, _ to: CGRect, progress: Double) -> CGRect {
        let p = CGFloat(min(1, max(0, progress)))
        return CGRect(
            x: from.origin.x + (to.origin.x - from.origin.x) * p,
            y: from.origin.y + (to.origin.y - from.origin.y) * p,
            width: from.size.width + (to.size.width - from.size.width) * p,
            height: from.size.height + (to.size.height - from.size.height) * p
        )
    }
}

public struct FacingBridge: Equatable, Sendable {
    public var rect: CGRect
    public var axis: Axis
    public init(rect: CGRect, axis: Axis) {
        self.rect = rect
        self.axis = axis
    }
}

/// Decorative cluster geometry. The overlay draws around rectangular windows; it does not reshape them.
public enum ClusterChrome {
    public static let proximity: CGFloat = 48
    public static let padding: CGFloat = 8
    public static let cornerRadius: CGFloat = 14
    public static let minimumOverlap: CGFloat = 40

    public static func union(of frames: [CGRect]) -> CGRect? {
        frames.reduce(into: nil as CGRect?) { result, frame in
            guard !frame.isNull, !frame.isEmpty else { return }
            result = result.map { $0.union(frame) } ?? frame
        }
    }

    public static func outline(around frames: [CGRect], padding: CGFloat = ClusterChrome.padding) -> CGRect? {
        union(of: frames)?.insetBy(dx: -padding, dy: -padding)
    }

    public static func bridges(frames: [CGRect], maxGap: CGFloat = ClusterChrome.proximity) -> [FacingBridge] {
        var result: [FacingBridge] = []
        guard frames.count >= 2 else { return result }
        for i in 0..<(frames.count - 1) {
            for j in (i + 1)..<frames.count {
                if let bridge = facingBridge(frames[i], frames[j], maxGap: maxGap) {
                    result.append(bridge)
                }
            }
        }
        return result
    }

    private static func facingBridge(_ a: CGRect, _ b: CGRect, maxGap: CGFloat) -> FacingBridge? {
        let left = a.minX <= b.minX ? a : b
        let right = a.minX <= b.minX ? b : a
        let horizontalGap = right.minX - left.maxX
        let verticalOverlapMin = max(left.minY, right.minY)
        let verticalOverlapMax = min(left.maxY, right.maxY)
        let verticalOverlap = verticalOverlapMax - verticalOverlapMin
        if horizontalGap > 0, horizontalGap <= maxGap, verticalOverlap >= minimumOverlap {
            return FacingBridge(
                rect: CGRect(x: left.maxX, y: verticalOverlapMin, width: horizontalGap, height: verticalOverlap),
                axis: .horizontal
            )
        }

        let top = a.minY <= b.minY ? a : b
        let bottom = a.minY <= b.minY ? b : a
        let verticalGap = bottom.minY - top.maxY
        let horizontalOverlapMin = max(top.minX, bottom.minX)
        let horizontalOverlapMax = min(top.maxX, bottom.maxX)
        let horizontalOverlap = horizontalOverlapMax - horizontalOverlapMin
        if verticalGap > 0, verticalGap <= maxGap, horizontalOverlap >= minimumOverlap {
            return FacingBridge(
                rect: CGRect(x: horizontalOverlapMin, y: top.maxY, width: horizontalOverlap, height: verticalGap),
                axis: .vertical
            )
        }
        return nil
    }
}

/// Overlay-only collapse toward the Dock. Window ownership and restore targets stay unchanged.
public enum MinimizeVisual {
    public static func easeIn(_ t: Double) -> Double {
        let x = min(1, max(0, t))
        return x * x * x
    }

    public static func collapsed(_ cluster: CGRect, toward dock: CGRect, progress: Double) -> CGRect {
        let p = easeIn(progress)
        let scale = CGFloat(1 - 0.88 * p)
        let size = CGSize(width: max(28, cluster.width * scale), height: max(28, cluster.height * scale))
        let target = CGRect(
            x: dock.midX - size.width / 2,
            y: dock.midY - size.height / 2,
            width: size.width,
            height: size.height
        )
        return FrameMotion.interpolate(cluster, target, progress: p)
    }
}

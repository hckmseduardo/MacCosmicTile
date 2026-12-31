import AppKit
import TileCore

/// Click-through decoration around tiled rectangles. Foreign windows stay rectangular underneath.
@MainActor final class ClusterOverlay {
    var panelIgnoresMouseEvents: Bool { panel.ignoresMouseEvents }

    private let panel: NSPanel
    private let canvas: ClusterCanvas
    private var collapseTimer: Timer?
    private var collapseStarted = Date()
    private var collapseFrom: CGRect = .zero
    private var collapseDock: CGRect = .zero
    private var collapseDesktopTop: CGFloat = 0

    init() {
        canvas = ClusterCanvas()
        panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        panel.isReleasedWhenClosed = false
        panel.contentView = canvas
    }

    func show(quartzFrames: [CGRect]) {
        stopCollapse()
        guard let outline = ClusterChrome.outline(around: quartzFrames) else { hide(); return }
        let desktopTop = NSScreen.screens.first?.frame.maxY ?? 0
        let frame = ScreenGeometry.appKitFrame(outline, desktopTop: desktopTop)
        canvas.desktopTop = desktopTop
        canvas.panelOrigin = frame.origin
        canvas.quartzFrames = quartzFrames
        canvas.collapseBlob = nil
        if panel.frame != frame { panel.setFrame(frame, display: true) }
        canvas.needsDisplay = true
        if !panel.isVisible { panel.orderFrontRegardless() }
    }

    func hide() {
        stopCollapse()
        panel.orderOut(nil)
        canvas.quartzFrames = []
        canvas.collapseBlob = nil
    }

    func collapseTowardDock(quartzFrames: [CGRect], dockQuartz: CGRect, reduceMotion: Bool) {
        guard !reduceMotion, let union = ClusterChrome.union(of: quartzFrames) else { hide(); return }
        stopCollapse()
        collapseFrom = union
        collapseDock = dockQuartz
        collapseDesktopTop = NSScreen.screens.first?.frame.maxY ?? 0
        collapseStarted = Date()
        collapseTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tickCollapse() }
        }
        tickCollapse()
    }

    private func tickCollapse() {
        let progress = min(1, Date().timeIntervalSince(collapseStarted) / FrameMotion.duration)
        let blob = MinimizeVisual.collapsed(collapseFrom, toward: collapseDock, progress: progress)
        let padded = blob.insetBy(dx: -ClusterChrome.padding, dy: -ClusterChrome.padding)
        let frame = ScreenGeometry.appKitFrame(padded, desktopTop: collapseDesktopTop)
        canvas.desktopTop = collapseDesktopTop
        canvas.panelOrigin = frame.origin
        canvas.quartzFrames = []
        canvas.collapseBlob = blob
        panel.setFrame(frame, display: true)
        canvas.needsDisplay = true
        if !panel.isVisible { panel.orderFrontRegardless() }
        if progress >= 1 { hide() }
    }

    private func stopCollapse() {
        collapseTimer?.invalidate()
        collapseTimer = nil
    }
}

@MainActor final class ClusterCanvas: NSView {
    var quartzFrames: [CGRect] = []
    var collapseBlob: CGRect?
    var desktopTop: CGFloat = 0
    var panelOrigin: CGPoint = .zero
    private let peach = NSColor(srgbRed: 1, green: 0.72, blue: 0.52, alpha: 0.95)

    override var isOpaque: Bool { false }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        peach.setStroke()
        peach.withAlphaComponent(0.88).setFill()
        if let blob = collapseBlob {
            let rect = local(blob)
            let path = NSBezierPath(roundedRect: rect, xRadius: min(rect.width, rect.height) / 2, yRadius: min(rect.width, rect.height) / 2)
            path.lineWidth = 4
            peach.withAlphaComponent(0.28).setFill()
            path.fill()
            path.stroke()
            return
        }
        for bridge in ClusterChrome.bridges(frames: quartzFrames) {
            let rect = local(bridge.rect).insetBy(dx: bridge.axis == .horizontal ? -2 : 6, dy: bridge.axis == .vertical ? -2 : 6)
            let radius = min(12, min(rect.width, rect.height) / 2)
            NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
        }
        for frame in quartzFrames {
            let rect = local(frame).insetBy(dx: 1.5, dy: 1.5)
            let path = NSBezierPath(roundedRect: rect, xRadius: ClusterChrome.cornerRadius, yRadius: ClusterChrome.cornerRadius)
            path.lineWidth = 3
            path.stroke()
        }
        if let outline = ClusterChrome.union(of: quartzFrames) {
            let rect = local(outline).insetBy(dx: -5, dy: -5)
            let path = NSBezierPath(roundedRect: rect, xRadius: ClusterChrome.cornerRadius + 4, yRadius: ClusterChrome.cornerRadius + 4)
            path.lineWidth = 4
            path.stroke()
        }
    }

    private func local(_ quartz: CGRect) -> CGRect {
        let appKit = ScreenGeometry.appKitFrame(quartz, desktopTop: desktopTop)
        return CGRect(x: appKit.minX - panelOrigin.x, y: appKit.minY - panelOrigin.y, width: appKit.width, height: appKit.height)
    }
}

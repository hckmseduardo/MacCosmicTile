import AppKit
import TileCore

@MainActor final class Controller {
    var monitorTiling = MonitorTiling()
    var enabled: Bool { !monitorTiling.active.isEmpty }
    var originalMonitors: [Int: String] = [:]
    let focusIndicator = FocusIndicator()
    var lastReconciliation = Date.distantPast
    var gap: Double = UserDefaults.standard.object(forKey: "gap") as? Double ?? 10
    var axis: Axis = .horizontal
    var automaticOrientation = true
    var previousFocus: Int?
    var commandWindow: AXUIElement?
    var lastScreens: [String: CGRect] = [:]
    var resizeMode = false
    var onResizeMode: ((Bool) -> Void)?
    var layouts: [String: WindowPages] = [:]
    // Only windows minimized through AX by CosmicTile are restored by the tiler.
    private struct ParkedWindow {
        let element: AXUIElement
        var reopenedAt: Date?
        var returningAt: Date?
    }
    private var parked: [Int: ParkedWindow] = [:]
    private struct PageFocus {
        let id: Int
        let previous: Int?
        let expires: Date = Date().addingTimeInterval(1.5)
        var attempted = false
    }
    private var pageFocus: PageFocus?
    var windows: [Int: ManagedWindow] = [:]
    var originals: [Int: CGRect] = [:]
    var originalWindows: [Int: AXUIElement] = [:]
    var floating: Set<Int> = []
    var timer: Timer?
    var failures = 0
    var onChange: (() -> Void)?
    var screens: [(String, CGRect)] {
        let primary = NSScreen.screens.first
        let top = primary?.frame.maxY ?? 0
        let menuHeight = primary.map { max(0, $0.frame.maxY - $0.visibleFrame.maxY) } ?? 0
        return NSScreen.screens.map { screen in
            let id = (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.stringValue ?? screen.localizedName
            return (id, ScreenGeometry.usableFrame(screen: screen.frame, visible: screen.visibleFrame, desktopTop: top, menuBarHeight: menuHeight))
        }
    }
    func monitor(for rect: CGRect) -> String? {
        screens.max { a, b in
            let ar = a.1.intersection(rect); let br = b.1.intersection(rect)
            return (ar.isNull ? 0 : ar.width * ar.height) < (br.isNull ? 0 : br.width * br.height)
        }?.0
    }
    var screenNames: [String: String] {
        Dictionary(NSScreen.screens.enumerated().map { index, screen in
            let id = (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.stringValue ?? screen.localizedName
            return (id, "Monitor \(index + 1) · \(screen.localizedName)")
        }, uniquingKeysWith: { a, _ in a })
    }
    func focusedMonitor() -> String? {
        if let focused = commandWindow ?? Accessibility.focused(), let rect = Accessibility.frame(focused), let id = monitor(for: rect) { return id }
        let pointer = NSEvent.mouseLocation
        if let screen = NSScreen.screens.first(where: { $0.frame.contains(pointer) }) {
            return (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.stringValue ?? screen.localizedName
        }
        return screens.first?.0
    }
    func ensurePermission() -> Bool {
        guard AXIsProcessTrusted() else {
            _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
            return false
        }
        return true
    }
    func startTimerIfNeeded() {
        guard enabled, timer == nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 0.12, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                if Date().timeIntervalSince(self.lastReconciliation) >= 0.35 {
                    self.reconcile(); self.lastReconciliation = Date()
                }
                self.refreshFocusHint()
            }
        }
    }
    func toggle(monitor requested: String? = nil) {
        guard let key = requested ?? focusedMonitor(), screens.contains(where: { $0.0 == key }) else { return }
        let wasEnabled = monitorTiling.isEnabled(key)
        if !wasEnabled && !ensurePermission() { return }
        monitorTiling.toggle(key)
        if wasEnabled { releaseMonitor(key) }
        if enabled { startTimerIfNeeded(); reconcile() }
        else { timer?.invalidate(); timer = nil }
        resizeMode = false; onResizeMode?(false)
        refreshFocusHint(); onChange?()
    }
    func toggleAll() {
        let connected = Set(screens.map(\.0))
        if connected.isSubset(of: monitorTiling.active) { stop(); return }
        guard ensurePermission() else { return }
        monitorTiling.toggleAll(connected: connected)
        startTimerIfNeeded(); reconcile(); refreshFocusHint(); onChange?()
    }
    func releaseMonitor(_ key: String) {
        let owned = originalMonitors.filter { $0.value == key }.map(\.key)
        let bounds = screens.first(where: { $0.0 == key })?.1
        for id in owned { releaseWindow(id, bounds: bounds) }
        layouts.removeValue(forKey: key)
    }

    private func releaseWindow(_ id: Int, bounds: CGRect?) {
        if let element = originalWindows[id] {
            if let parkedWindow = parked[id] {
                if !Accessibility.isClosed(parkedWindow.element) {
                    let minimized = Accessibility.minimized(parkedWindow.element)
                    if minimized != false && !Accessibility.setMinimized(false, of: parkedWindow.element) { return }
                }
                parked.removeValue(forKey: id)
            }
            if let bounds, let frame = originals[id], let actual = Accessibility.frame(element),
               monitor(for: actual) == originalMonitors[id] {
                Accessibility.setFrame(ScreenGeometry.clamped(frame, to: bounds), of: element)
            }
        }
        originals.removeValue(forKey: id)
        originalWindows.removeValue(forKey: id)
        originalMonitors.removeValue(forKey: id)
        floating.remove(id)
    }
    func stop() {
        timer?.invalidate(); timer = nil
        resizeMode = false; onResizeMode?(false); previousFocus = nil; pageFocus = nil; lastScreens.removeAll()
        for key in Set(originalMonitors.values) { releaseMonitor(key) }
        monitorTiling.disableAll(); layouts.removeAll()
        focusIndicator.hide(); onChange?()
    }
    func refreshFocusHint() {
        guard enabled, AXIsProcessTrusted(), let element = Accessibility.focused(),
              let rect = Accessibility.frame(element), let key = monitor(for: rect), monitorTiling.isEnabled(key) else {
            focusIndicator.hide(); return
        }
        let id = Int(CFHash(element))
        guard Accessibility.minimized(element) != true,
              layouts[key]?.current?.ids.contains(id) == true || floating.contains(id) else {
            focusIndicator.hide(); return
        }
        focusIndicator.show(around: rect)
        if windows[id] != nil { previousFocus = id }
    }
    func reconcile() {
        guard enabled, AXIsProcessTrusted() else { if enabled { stop() }; return }
        // Never fight an in-progress mouse drag or resize.
        guard (NSEvent.pressedMouseButtons & 1) == 0 else { return }
        let before = layouts
        let screenSnapshot = Dictionary(screens, uniquingKeysWith: { a, _ in a })
        let focused = liveFocus()
        let found = Accessibility.windows().sorted { a, b in
            if a.id == focused { return b.id != focused }
            if b.id == focused { return false }
            if a.frame.minX != b.frame.minX { return a.frame.minX < b.frame.minX }
            if a.frame.minY != b.frame.minY { return a.frame.minY < b.frame.minY }
            return a.id < b.id
        }
        windows = Dictionary(found.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let oldActive = monitorTiling.active
        monitorTiling.reconcile(connected: Set(screenSnapshot.keys))
        for key in Set(originalMonitors.values).subtracting(monitorTiling.active) {
            releaseMonitor(key)
        }
        for id in parked.keys {
            if let key = originalMonitors[id], layouts[key]?.contains(id) != true {
                releaseWindow(id, bounds: screenSnapshot[key])
            }
        }
        if !enabled {
            timer?.invalidate(); timer = nil; focusIndicator.hide()
            if oldActive != monitorTiling.active { onChange?() }
            return
        }

        for key in Array(layouts.keys) {
            for id in layouts[key]?.ids ?? [] {
                if let parkedWindow = parked[id] {
                    if Accessibility.isClosed(parkedWindow.element) {
                        releaseWindow(id, bounds: nil)
                    } else if windows[id] == nil {
                        // Minimized windows are absent from the on-screen CG list.
                        // Retain membership while the Dock restores a window.
                        continue
                    }
                }
                if windows[id].flatMap({ monitor(for: $0.frame) }) != key || floating.contains(id) {
                    layouts[key]?.remove(id)
                    if windows[id] != nil {
                        // A window that surfaced on another monitor is already
                        // visible there. Its new monitor can take ownership.
                        releaseWindow(id, bounds: nil)
                    }
                }
            }
        }
        for (id, element) in originalWindows where windows[id] == nil && parked[id] == nil {
            if Accessibility.isClosed(element) { releaseWindow(id, bounds: nil) }
        }
        for w in found where !floating.contains(w.id) {
            guard let key = monitor(for: w.frame), let area = screenSnapshot[key],
                  monitorTiling.isEnabled(key), layouts[key]?.contains(w.id) != true else { continue }
            if originalMonitors[w.id] != key { originals[w.id] = w.frame }
            originals[w.id] = originals[w.id] ?? w.frame
            originalWindows[w.id] = w.element
            originalMonitors[w.id] = key
            layouts[key, default: WindowPages()].insert(w.id, focused: focused, previous: previousFocus,
                                                         area: area, gap: gap, manualAxis: automaticOrientation ? nil : axis)
        }
        if let request = pageFocus, !layouts.values.contains(where: { $0.current?.ids.contains(request.id) == true })
            || Date() >= request.expires || (focused != nil && focused != request.previous) {
            pageFocus = nil
        }
        var selectedPageWindow: Int?
        if pageFocus == nil, let focused, let key = windows[focused].flatMap({ monitor(for: $0.frame) }),
           layouts[key]?.select(focused) == true {
            selectedPageWindow = focused
            exitResizeMode()
        }
        let changedVisibility = syncPageVisibility(preserve: selectedPageWindow)
        if before != layouts || lastScreens != screenSnapshot || changedVisibility { apply() }
        lastScreens = screenSnapshot
        if before != layouts || oldActive != monitorTiling.active { onChange?() }
        if let focused, windows[focused] != nil { previousFocus = focused }
    }

    private func liveFocus() -> Int? {
        Accessibility.focused().map { Int(CFHash($0)) }
    }

    @discardableResult private func syncPageVisibility(preserve selected: Int? = nil) -> Bool {
        var changed = false
        var restored: Set<Int> = []
        let now = Date()
        for pages in layouts.values {
            for id in pages.current?.ids ?? [] {
                guard let entry = parked[id] else { continue }
                if Accessibility.minimized(entry.element) == false {
                    // Keep ownership until the restored window returns to the CG snapshot.
                    guard windows[id] != nil else { continue }
                    parked.removeValue(forKey: id)
                    changed = true
                } else if entry.returningAt.map({ now.timeIntervalSince($0) >= 1.5 }) ?? true,
                          Accessibility.setMinimized(false, of: entry.element) {
                    parked[id]?.returningAt = now
                    restored.insert(id)
                }
            }
        }
        let actual = liveFocus()
        if let request = pageFocus, !request.attempted, actual != request.id,
           actual == request.previous || actual == nil || actual.map(restored.contains) == true,
           let target = originalWindows[request.id], Accessibility.minimized(target) == false {
            Accessibility.focus(target)
            pageFocus?.attempted = true
        } else if let selected, actual != selected, actual == nil || actual.map(restored.contains) == true,
                  let target = windows[selected]?.element {
            Accessibility.focus(target)
        }
        for (key, pages) in layouts {
            let visible = Set(pages.current?.ids ?? [])
            for id in pages.ids where !visible.contains(id) {
                guard let element = windows[id]?.element, Accessibility.minimized(element) == false else { continue }
                if let entry = parked[id] {
                    if entry.returningAt == nil, let reopenedAt = entry.reopenedAt {
                        if now.timeIntervalSince(reopenedAt) < 0.45 { continue }
                    } else if entry.returningAt == nil {
                        parked[id]?.reopenedAt = now
                        continue
                    }
                }
                if liveFocus() == id { continue }
                if Accessibility.setMinimized(true, of: element) || Accessibility.minimized(element) == true {
                    parked[id] = ParkedWindow(element: element)
                } else if Accessibility.minimized(element) == false {
                    // Some apps advertise AXMinimized as writable but refuse
                    // the action. Release the window as floating.
                    parked.removeValue(forKey: id)
                    layouts[key]?.remove(id)
                    floating.insert(id)
                    if let frame = originals[id] { Accessibility.setFrame(frame, of: element) }
                }
                changed = true
            }
        }
        return changed
    }

    func apply() {
        guard enabled else { return }
        failures = 0
        for (key, rect) in screens where monitorTiling.isEnabled(key) {
            for (id, frame) in layouts[key]?.current?.frames(in: rect.insetBy(dx: gap, dy: gap), gap: gap) ?? [:] {
                guard let w = windows[id], parked[id] == nil, Accessibility.minimized(w.element) == false else { continue }
                if !Accessibility.setFrame(frame, of: w.element) { failures += 1 }
                if let actual = Accessibility.frame(w.element) { windows[id] = ManagedWindow(id: id, element: w.element, frame: actual) }
            }
        }
    }

    private func exitResizeMode() {
        if resizeMode { resizeMode = false; onResizeMode?(false) }
    }

    func pagePosition(on key: String) -> (number: Int, count: Int) {
        guard let pages = layouts[key], pages.count > 0 else { return (0, 0) }
        return (pages.active + 1, pages.count)
    }

    func turnPage(forward: Bool) {
        guard let key = focusedMonitor(), let id = layouts[key]?.turn(forward: forward) else { return }
        exitResizeMode()
        pageFocus = PageFocus(id: id, previous: liveFocus())
        syncPageVisibility()
        apply()
        refreshFocusHint()
        onChange?()
    }
    func current() -> (Int, String)? {
        guard let element = commandWindow ?? Accessibility.focused() else { return nil }
        let id = Int(CFHash(element))
        guard let key = layouts.first(where: { $0.value.current?.ids.contains(id) == true })?.key ?? windows[id].flatMap({ monitor(for: $0.frame) }) else { return nil }
        return (id, key)
    }
    func floatFocused() {
        guard enabled, let (id, key) = current(), monitorTiling.isEnabled(key) else { return }
        if floating.remove(id) == nil {
            floating.insert(id); layouts[key]?.remove(id)
            if let frame = originals[id], let w = windows[id] { Accessibility.setFrame(frame, of: w.element) }
        }
        reconcile(); apply()
    }
    func neighbor(_ dx: Double, _ dy: Double, swap: Bool = false) {
        if resizeMode && !swap { resizeDirection(dx, dy); return }
        guard enabled, let (id, key) = current(), let origin = windows[id]?.frame else { return }
        var candidates: [ManagedWindow] = []
        for candidateID in layouts[key]?.current?.ids ?? [] {
            guard candidateID != id, let w = windows[candidateID] else { continue }
            let distanceX = Double(w.frame.midX - origin.midX)
            let distanceY = Double(w.frame.midY - origin.midY)
            if distanceX * dx + distanceY * dy > 1 { candidates.append(w) }
        }
        let target = candidates.min { a, b in
            func score(_ r: CGRect) -> Double {
                let x = r.midX - origin.midX; let y = r.midY - origin.midY
                return abs(x * dx + y * dy) + 3 * abs(x * dy - y * dx)
            }
            return score(a.frame) < score(b.frame)
        }
        guard let target else { return }
        if swap { layouts[key]?.editCurrent { $0.swapping(id, target.id) }; apply() }
        else { Accessibility.focus(target.element) }
    }
    func resize(_ delta: Double) {
        guard enabled, let (id, key) = current(), monitorTiling.isEnabled(key) else { return }
        layouts[key]?.editCurrent { $0.resizing(id, delta: delta) }; apply()
    }
    func nextMonitor() {
        guard enabled, let (id, key) = current(), let w = windows[id], screens.count > 1, let index = screens.firstIndex(where: { $0.0 == key }) else { return }
        let destination = screens[(index + 1) % screens.count]
        let transferFrame = ScreenGeometry.clamped(w.frame, to: destination.1.insetBy(dx: gap, dy: gap))
        var placed = transferFrame
        placed.origin = CGPoint(x: destination.1.minX + gap, y: destination.1.minY + gap)
        guard Accessibility.setFrame(placed, of: w.element),
              let actual = Accessibility.frame(w.element), monitor(for: actual) == destination.0 else { return }
        layouts[key]?.remove(id)
        releaseWindow(id, bounds: nil)
        Accessibility.focus(w.element)
        reconcile()
        apply()
        refreshFocusHint()
    }
    func toggleResize() {
        guard enabled, let (id, key) = current(), layouts[key]?.current?.ids.contains(id) == true else { return }
        resizeMode.toggle(); onResizeMode?(resizeMode)
    }
    func resizeDirection(_ x: Double, _ y: Double) {
        guard enabled, let (id, key) = current(), monitorTiling.isEnabled(key) else { return }
        let direction: Axis = x == 0 ? .vertical : .horizontal
        let delta = (x == 0 ? y : x) * 0.04
        layouts[key]?.editCurrent { $0.resizing(id, axis: direction, delta: delta) }
        apply()
    }
    func rotateFocused() {
        guard enabled, let (id, key) = current(), monitorTiling.isEnabled(key) else { return }
        layouts[key]?.editCurrent { $0.rotating(id) }; apply()
    }
}

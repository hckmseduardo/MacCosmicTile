import AppKit
import TileCore

@MainActor final class ReminderControls {
    private let defaults: UserDefaults
    private let launchTime = Date().timeIntervalSince1970
    private let origin = ContinuousClock.now
    private let stateKey = "reminders.session.v1"
    private var savedState = DesktopReminders()
    private(set) var state = DesktopReminders()
    private var ticker: Timer?
    private var timerCards: [Int: TimerCard] = [:]
    private var browserTarget: NSRunningApplication?
    private var waterAlert: NSPanel?
    private var waterConfirmation: (panel: NSPanel, expiresAt: ContinuousClock.Instant)?
    private let waterDetail = NSTextField(labelWithString: "")
    var onChange: (() -> Void)?
    private(set) var waterEnabled = false
    private(set) var waterMinutes = 30
    private(set) var servingML = 250

    init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    private var now: Double {
        let elapsed = origin.duration(to: .now).components
        return launchTime + Double(elapsed.seconds) + Double(elapsed.attoseconds) / 1e18
    }
    private var waterInterval: Double? { waterEnabled ? Double(waterMinutes * 60) : nil }
    var waterStatus: String {
        guard let deadline = state.waterDue else { return "Desativado" }
        return "Próximo lembrete em \(Self.clockText(deadline - now))"
    }

    func start() {
        waterMinutes = savedMinutes("reminders.waterMinutes", fallback: 30)
        if let stored = defaults.object(forKey: "reminders.waterServingML") as? Int {
            servingML = min(5000, max(1, stored))
        }
        waterEnabled = defaults.bool(forKey: "reminders.waterEnabled")
        let legacyMinutes = defaults.bool(forKey: "reminders.timerEnabled")
            ? savedMinutes("reminders.timerMinutes", fallback: 5) : nil
        if let data = defaults.data(forKey: stateKey),
           let session = try? JSONDecoder().decode(DesktopReminders.self, from: data) {
            state = session
            savedState = session
        } else if let legacyMinutes {
            // Earlier versions could enable an idle timer without saving a session.
            state.addTimer(minutes: legacyMinutes)
        }
        state.restore(legacyTimerMinutes: legacyMinutes, waterInterval: waterInterval, at: now)
        updateTicker()
    }

    func stop() {
        ticker?.invalidate()
        ticker = nil
        for card in timerCards.values { card.panel.orderOut(nil) }
        waterAlert?.orderOut(nil)
        closeWaterConfirmation()
    }

    private func savedMinutes(_ key: String, fallback: Int) -> Int {
        defaults.object(forKey: key) == nil ? fallback : Self.validMinutes(defaults.integer(forKey: key))
    }

    static func validMinutes(_ minutes: Int) -> Int { min(999, max(1, minutes)) }

    func setServing(_ ml: Int) {
        servingML = min(5000, max(1, ml))
        defaults.set(servingML, forKey: "reminders.waterServingML")
        waterDetail.stringValue = "Uma porção · \(servingML) mL"
    }

    func setWaterMinutes(_ minutes: Int) {
        waterMinutes = Self.validMinutes(minutes)
        defaults.set(waterMinutes, forKey: "reminders.waterMinutes")
        updateWaterInterval()
    }

    func setWaterEnabled(_ enabled: Bool) {
        guard enabled != waterEnabled else { return }
        waterEnabled = enabled
        defaults.set(enabled, forKey: "reminders.waterEnabled")
        if !enabled { closeWaterConfirmation() }
        updateWaterInterval()
        updateTicker()
    }

    private func updateWaterInterval() {
        state.setWaterInterval(waterInterval, at: now)
        refresh()
    }

    @discardableResult
    func addTimer() -> Int {
        let id = state.addTimer()
        updateTicker()
        return id
    }

    func removeTimer(_ id: Int) {
        state.timers.removeAll { $0.id == id }
        timerCards.removeValue(forKey: id)?.panel.close()
        updateTicker()
    }

    func showTimer(_ id: Int) {
        changeTimer(id) { $0.hidden = false }
        timerCards[id]?.panel.orderFrontRegardless()
    }

    func changeTimer(_ id: Int, _ change: (inout ReminderTimer) -> Void) {
        guard let index = state.timers.firstIndex(where: { $0.id == id }) else { return }
        change(&state.timers[index])
        refresh()
    }

    func toggleTimer(_ id: Int) {
        let current = now
        changeTimer(id) { $0.toggle(at: current) }
    }

    func rememberBrowserTarget(_ app: NSRunningApplication?) {
        guard let app, app.processIdentifier != ProcessInfo.processInfo.processIdentifier else { return }
        browserTarget = app
    }

    func currentBrowserURL() -> URL? {
        rememberBrowserTarget(NSWorkspace.shared.frontmostApplication)
        return browserTarget.flatMap { BrowserPage.url(in: $0) }
    }

    private func updateTicker() {
        if !state.timers.isEmpty || waterEnabled {
            if ticker == nil {
                let timer = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in
                    MainActor.assumeIsolated { self?.refresh() }
                }
                RunLoop.main.add(timer, forMode: .common)
                ticker = timer
            }
        } else {
            ticker?.invalidate()
            ticker = nil
        }
        refresh()
    }

    private func refresh() {
        let current = now
        state.update(at: current)
        if state != savedState, let data = try? JSONEncoder().encode(state) {
            defaults.set(data, forKey: stateKey)
            savedState = state
        }
        for timer in state.timers {
            if timer.hidden {
                if let panel = timerCards[timer.id]?.panel, panel.isVisible { panel.orderOut(nil) }
                continue
            }
            let card: TimerCard
            if let existing = timerCards[timer.id] {
                card = existing
            } else {
                card = TimerCard(timer: timer, controls: self)
                position(card.panel)
                timerCards[timer.id] = card
            }
            let justFinished = card.refresh(timer, now: current)
            if justFinished || !card.panel.isVisible {
                keepOnScreen(card.panel)
                card.panel.orderFrontRegardless()
            }
        }
        if state.waterAlert, waterAlert == nil {
            waterDetail.stringValue = "Uma porção · \(servingML) mL"
            let confirm = ActionButton("Já bebi") { [weak self] in
                self?.confirmWater()
            }
            let skip = ActionButton("Pular") { [weak self] in
                self?.state.dismissWater()
                self?.refresh()
            }
            waterAlert = makeAlert(title: "Hora de beber água", detail: waterDetail,
                                  color: .systemCyan, actions: [confirm, skip], escape: skip)
        }
        refreshAlerts()
        onChange?()
    }

    private func confirmWater() {
        guard state.waterAlert else { return }
        let date = Date()
        state.confirmWater(at: date, milliliters: servingML)
        let total = state.waterTotals(at: date).today
        let detail = NSTextField(labelWithString: "Você já bebeu \(total) mL de água hoje.")
        let close = ActionButton("Fechar") { [weak self] in self?.closeWaterConfirmation() }
        let confirmation = makeAlert(title: "Parabéns!", detail: detail, color: .systemGreen,
                                     actions: [close], escape: close)
        if let waterAlert { confirmation.setFrameOrigin(waterAlert.frame.origin) }
        waterConfirmation = (confirmation, ContinuousClock.now + .seconds(5))
        refresh()
    }

    private func closeWaterConfirmation() {
        waterConfirmation?.panel.close()
        waterConfirmation = nil
    }

    private func position(_ panel: NSPanel) {
        guard let frame = activeScreen?.visibleFrame else { return }
        let stepX = panel.frame.width + 12
        let stepY = panel.frame.height + 12
        let columns = max(1, Int((frame.width - 36) / stepX))
        let rows = max(1, Int((frame.height - 36) / stepY))
        let occupied = timerCards.values.filter { $0.panel.isVisible }.map { $0.panel.frame }
        for slot in 0 ..< columns * rows {
            let point = NSPoint(x: frame.minX + 18 + CGFloat(slot / rows) * stepX,
                                y: frame.maxY - 18 - CGFloat(slot % rows) * stepY)
            let candidate = NSRect(x: point.x, y: point.y - panel.frame.height,
                                   width: panel.frame.width, height: panel.frame.height)
            if !occupied.contains(where: { $0.intersects(candidate) }) {
                panel.setFrameTopLeftPoint(point)
                return
            }
        }
        let offset = CGFloat(occupied.count % 10) * 22
        panel.setFrameTopLeftPoint(NSPoint(x: frame.minX + 18 + offset, y: frame.maxY - 18 - offset))
    }

    private func keepOnScreen(_ panel: NSPanel) {
        if NSScreen.screens.allSatisfy({ !$0.visibleFrame.contains(panel.frame) }),
           let frame = (panel.screen ?? activeScreen)?.visibleFrame {
            panel.setFrameOrigin(ScreenGeometry.clamped(panel.frame, to: frame).origin)
        }
    }

    func screenChanged() {
        for card in timerCards.values { keepOnScreen(card.panel) }
        refreshAlerts()
    }

    private var activeScreen: NSScreen? {
        NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
    }

    private func refreshAlerts() {
        if let confirmation = waterConfirmation,
           state.waterAlert || ContinuousClock.now >= confirmation.expiresAt {
            closeWaterConfirmation()
        }
        if !state.waterAlert {
            waterAlert?.orderOut(nil)
        }
        guard let panel = state.waterAlert ? waterAlert : waterConfirmation?.panel,
              let frame = (panel.screen ?? activeScreen)?.visibleFrame else { return }
        let point = NSPoint(x: max(frame.minX, frame.maxX - panel.frame.width - 18), y: frame.minY + 18)
        if panel.frame.origin != point { panel.setFrameOrigin(point) }
        if !panel.isVisible { panel.orderFrontRegardless() }
    }

    private func makeAlert(title: String, detail: NSTextField, color: NSColor,
                           actions: [ActionButton], escape: ActionButton) -> NSPanel {
        let heading = NSTextField(labelWithString: title)
        heading.font = .systemFont(ofSize: 15, weight: .semibold)
        heading.textColor = color
        for button in actions { button.bezelStyle = .rounded }
        escape.keyEquivalent = String(UnicodeScalar(27))
        escape.keyEquivalentModifierMask = []
        let panel = ReminderPanel(views: [heading, detail, NSStackView(views: actions)], width: 325, height: 104)
        panel.title = title
        panel.setAccessibilityLabel(title)
        return panel
    }

    static func clockText(_ remaining: Double) -> String {
        let seconds = Int(max(0, remaining.rounded(.up)))
        return String(format: "%02d:%02d", seconds / 60, seconds % 60)
    }
}

@MainActor final class ReminderSettings: NSObject, NSTextFieldDelegate {
    let timer = NSStackView()
    let water = NSStackView()
    private let controls: ReminderControls
    private let timerList = NSPopUpButton()
    private var timerIDs: [Int] = []
    private let waterMinutes = NSTextField()
    private let serving = NSTextField()
    private var statistics: HydrationStatistics?
    private let nextWater = NSTextField(labelWithString: "")
    private var remove: ActionButton?
    private var reveal: ActionButton?

    init(controls: ReminderControls) {
        self.controls = controls
        super.init()
        let waterToggle = ActionButton("Ativar lembrete de hidratação") { [weak self] in
            guard let self else { return }
            commitMinutes()
            controls.setWaterEnabled(!controls.waterEnabled)
        }
        waterToggle.setButtonType(.switch)
        waterToggle.state = controls.waterEnabled ? .on : .off
        let add = ActionButton("Novo temporizador") { [weak self] in
            guard let self else { return }
            let id = controls.addTimer()
            timerList.selectItem(withTag: id)
        }
        let show = ActionButton("Mostrar") { [weak self] in
            guard let self, let id = timerList.selectedItem?.tag else { return }
            controls.showTimer(id)
        }
        let delete = ActionButton("Remover") { [weak self] in
            guard let self, let id = timerList.selectedItem?.tag else { return }
            controls.removeTimer(id)
        }
        timerList.setAccessibilityLabel("Temporizadores")
        timerList.widthAnchor.constraint(equalToConstant: 172).isActive = true
        for button in [add, show, delete] { button.bezelStyle = .rounded }
        reveal = show
        remove = delete
        let interval = numberRow("Intervalo em minutos", field: waterMinutes, value: controls.waterMinutes)
        let amount = numberRow("Volume por confirmação (mL)", field: serving, value: controls.servingML)
        let history = ActionButton("Estatísticas de hidratação…") { [weak self] in
            guard let self else { return }
            if statistics == nil { statistics = HydrationStatistics() }
            statistics?.show(controls.state, on: water.window?.screen)
        }
        history.bezelStyle = .rounded
        for (section, views) in [
            (timer, [add, NSStackView(views: [timerList, show, delete])] as [NSView]),
            (water, [waterToggle, interval, amount, nextWater, history] as [NSView])
        ] {
            section.orientation = .vertical
            section.alignment = .leading
            section.spacing = 8
            for view in views { section.addArrangedSubview(view) }
        }
        nextWater.textColor = .secondaryLabelColor
        NotificationCenter.default.addObserver(self, selector: #selector(calendarChanged),
                                               name: .NSCalendarDayChanged, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(calendarChanged),
                                               name: .NSSystemTimeZoneDidChange, object: nil)
        controls.onChange = { [weak self] in self?.refreshStatus() }
        refreshStatus()
    }

    @objc private func calendarChanged() { statistics?.refresh(controls.state, force: true) }

    func controlTextDidEndEditing(_ notification: Notification) {
        if notification.object as? NSTextField === serving {
            controls.setServing(Int(serving.stringValue) ?? controls.servingML)
            serving.integerValue = controls.servingML
        } else { commitMinutes() }
    }

    private func numberRow(_ title: String, field: NSTextField, value: Int) -> NSStackView {
        field.delegate = self
        field.integerValue = value
        field.setAccessibilityLabel(title)
        field.widthAnchor.constraint(equalToConstant: 64).isActive = true
        return NSStackView(views: [NSTextField(labelWithString: title), field])
    }

    private func commitMinutes() {
        let interval = Int(waterMinutes.currentEditor()?.string ?? waterMinutes.stringValue) ?? controls.waterMinutes
        controls.setWaterMinutes(interval)
        waterMinutes.integerValue = controls.waterMinutes
    }

    private func refreshStatus() {
        let ids = controls.state.timers.map(\.id)
        if ids != timerIDs {
            let selection = timerList.selectedItem?.tag
            timerList.removeAllItems()
            for id in ids {
                timerList.addItem(withTitle: String(id))
                timerList.lastItem?.tag = id
            }
            if let selection { timerList.selectItem(withTag: selection) }
            timerIDs = ids
        }
        for (item, timer) in zip(timerList.itemArray, controls.state.timers) where item.title != timer.displayName {
            item.title = timer.displayName
            if item == timerList.selectedItem { timerList.synchronizeTitleAndSelectedItem() }
        }
        timerList.isHidden = ids.isEmpty
        reveal?.isHidden = ids.isEmpty
        remove?.isHidden = ids.isEmpty
        statistics?.refresh(controls.state)
        let status = controls.waterStatus
        if nextWater.stringValue != status { nextWater.stringValue = status }
    }
}

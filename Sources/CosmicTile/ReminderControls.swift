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
    private var timerPanel: NSPanel?
    private var timerAlert: NSPanel?
    private var waterAlert: NSPanel?
    private let waterDetail = NSTextField(labelWithString: "")
    private let clock = NSTextField(labelWithString: "")
    private let status = NSTextField(labelWithString: "")
    private let progress = NSProgressIndicator()
    private var timerAction: ActionButton?
    var onChange: (() -> Void)?
    private(set) var timerEnabled = false
    private(set) var waterEnabled = false
    private(set) var timerMinutes = 5
    private(set) var waterMinutes = 30
    private(set) var servingML = 250

    init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    private var now: Double {
        let elapsed = origin.duration(to: .now).components
        return launchTime + Double(elapsed.seconds) + Double(elapsed.attoseconds) / 1e18
    }
    private var timerDuration: Double { Double(timerMinutes * 60) }
    private var waterInterval: Double? { waterEnabled ? Double(waterMinutes * 60) : nil }
    var actionTitle: String {
        switch state.countdown {
        case .idle: "Iniciar"
        case .running: "Pausar"
        case .paused: "Retomar"
        case .finished: "Reiniciar"
        }
    }
    var waterStatus: String {
        guard let deadline = state.waterDue else { return "Desativado" }
        return "Próximo lembrete em \(Self.clockText(deadline - now))"
    }

    func start() {
        timerMinutes = savedMinutes("reminders.timerMinutes", fallback: 5)
        waterMinutes = savedMinutes("reminders.waterMinutes", fallback: 30)
        timerEnabled = defaults.bool(forKey: "reminders.timerEnabled")
        if let stored = defaults.object(forKey: "reminders.waterServingML") as? Int {
            servingML = min(5000, max(1, stored))
        }
        waterEnabled = defaults.bool(forKey: "reminders.waterEnabled")
        if let data = defaults.data(forKey: stateKey),
           let session = try? JSONDecoder().decode(DesktopReminders.self, from: data) {
            state = session
            savedState = session
        }
        state.restore(timerEnabled: timerEnabled, waterInterval: waterInterval, at: now)
        if timerEnabled && !state.timerHidden { showTimer() }
        updateTicker()
    }

    func stop() {
        ticker?.invalidate()
        ticker = nil
        timerPanel?.orderOut(nil)
        timerAlert?.orderOut(nil)
        waterAlert?.orderOut(nil)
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

    func setMinutes(timer: Int, water: Int) {
        timerMinutes = Self.validMinutes(timer)
        waterMinutes = Self.validMinutes(water)
        defaults.set(timerMinutes, forKey: "reminders.timerMinutes")
        defaults.set(waterMinutes, forKey: "reminders.waterMinutes")
        updateWaterInterval()
    }

    func setTimerEnabled(_ enabled: Bool) {
        guard enabled != timerEnabled else { return }
        timerEnabled = enabled
        defaults.set(enabled, forKey: "reminders.timerEnabled")
        state.resetTimer()
        if enabled { showTimer() }
        else { timerPanel?.orderOut(nil) }
        updateTicker()
    }

    func setWaterEnabled(_ enabled: Bool) {
        guard enabled != waterEnabled else { return }
        waterEnabled = enabled
        defaults.set(enabled, forKey: "reminders.waterEnabled")
        updateWaterInterval()
        updateTicker()
    }

    private func updateWaterInterval() {
        state.setWaterInterval(waterInterval, at: now)
        refresh()
    }

    func toggleTimer() {
        guard timerEnabled else { return }
        state.toggleTimer(at: now, duration: timerDuration)
        refresh()
    }

    private func updateTicker() {
        if timerEnabled || waterEnabled {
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
        if timerPanel?.isVisible == true {
            let remaining = state.timerRemaining(at: current, duration: timerDuration)
            clock.stringValue = Self.clockText(remaining)
            progress.doubleValue = state.timerLength > 0 ? remaining / state.timerLength : 1
            status.stringValue = switch state.countdown {
            case .idle: "Pronto para iniciar"
            case .running: "Em andamento"
            case .paused: "Em pausa"
            case .finished: "Tempo esgotado"
            }
            timerAction?.title = actionTitle
        }
        if state.timerAlert, timerAlert == nil {
            let ok = ActionButton("OK") { [weak self] in
                self?.state.dismissTimer()
                self?.refresh()
            }
            timerAlert = makeAlert(title: "Tempo esgotado", detail: NSTextField(labelWithString: "A contagem regressiva terminou."),
                                  color: .systemOrange, actions: [ok], escape: ok)
        }
        if state.waterAlert, waterAlert == nil {
            waterDetail.stringValue = "Uma porção · \(servingML) mL"
            let confirm = ActionButton("Já bebi") { [weak self] in
                guard let self else { return }
                state.confirmWater(at: Date(), milliliters: servingML)
                refresh()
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

    func showTimer() {
        guard timerEnabled else { return }
        state.timerHidden = false
        if timerPanel == nil {
            let hide = ActionButton("Ocultar") { [weak self] in
                guard let self else { return }
                state.timerHidden = true
                timerPanel?.orderOut(nil)
                refresh()
            }
            hide.keyEquivalent = String(UnicodeScalar(27))
            hide.keyEquivalentModifierMask = []
            let title = NSTextField(labelWithString: "Temporizador")
            title.font = .systemFont(ofSize: 14, weight: .semibold)
            title.textColor = .systemCyan
            let header = NSStackView(views: [title, hide])
            clock.font = .monospacedDigitSystemFont(ofSize: 40, weight: .semibold)
            clock.setAccessibilityLabel("Tempo restante")
            status.textColor = .secondaryLabelColor
            progress.isIndeterminate = false
            progress.maxValue = 1
            progress.controlSize = .small
            let action = ActionButton(actionTitle) { [weak self] in self?.toggleTimer() }
            timerAction = action
            let reset = ActionButton("Zerar") { [weak self] in
                self?.state.resetTimer()
                self?.refresh()
            }
            for button in [hide, action, reset] { button.bezelStyle = .rounded }
            let panel = makePanel(views: [header, clock, progress, status, NSStackView(views: [action, reset])],
                                  width: 270, height: 174)
            header.distribution = .equalSpacing
            header.widthAnchor.constraint(equalToConstant: 238).isActive = true
            progress.widthAnchor.constraint(equalToConstant: 238).isActive = true
            panel.isMovableByWindowBackground = true
            panel.setAccessibilityLabel("Temporizador flutuante")
            if let frame = activeScreen?.visibleFrame {
                panel.setFrameTopLeftPoint(NSPoint(x: frame.minX + 24, y: frame.maxY - 24))
            }
            timerPanel = panel
        }
        screenChanged()
        timerPanel?.orderFrontRegardless()
        refresh()
    }

    func screenChanged() {
        if let timerPanel, NSScreen.screens.allSatisfy({ !$0.visibleFrame.contains(timerPanel.frame) }),
           let frame = (timerPanel.screen ?? activeScreen)?.visibleFrame {
            timerPanel.setFrameOrigin(ScreenGeometry.clamped(timerPanel.frame, to: frame).origin)
        }
        refreshAlerts()
    }

    private var activeScreen: NSScreen? {
        NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
    }

    private func refreshAlerts() {
        let alerts = [(state.timerAlert, timerAlert), (state.waterAlert, waterAlert)]
        let screen = alerts.first { $0.0 && $0.1?.isVisible == true }?.1?.screen ?? activeScreen
        var bottom = (screen?.visibleFrame.minY ?? 0) + 18
        for (shown, panel) in alerts {
            guard let panel else { continue }
            guard shown, let frame = screen?.visibleFrame else { panel.orderOut(nil); continue }
            let origin = NSPoint(x: max(frame.minX, frame.maxX - panel.frame.width - 18), y: bottom)
            if panel.frame.origin != origin { panel.setFrameOrigin(origin) }
            if !panel.isVisible { panel.orderFrontRegardless() }
            bottom = panel.frame.maxY + 10
        }
    }

    private func makeAlert(title: String, detail: NSTextField, color: NSColor,
                           actions: [ActionButton], escape: ActionButton) -> NSPanel {
        let heading = NSTextField(labelWithString: title)
        heading.font = .systemFont(ofSize: 15, weight: .semibold)
        heading.textColor = color
        for button in actions { button.bezelStyle = .rounded }
        escape.keyEquivalent = String(UnicodeScalar(27))
        escape.keyEquivalentModifierMask = []
        let panel = makePanel(views: [heading, detail, NSStackView(views: actions)], width: 325, height: 104)
        panel.title = title
        panel.setAccessibilityLabel(title)
        return panel
    }

    private func makePanel(views: [NSView], width: CGFloat, height: CGFloat) -> NSPanel {
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: width, height: height),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.appearance = NSAppearance(named: .darkAqua)
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.hasShadow = true
        let content = PreferencesBackground()
        let stack = NSStackView(views: views)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 6
        stack.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: content.trailingAnchor, constant: -16),
            stack.centerYAnchor.constraint(equalTo: content.centerYAnchor)
        ])
        panel.contentView = content
        return panel
    }

    private static func clockText(_ remaining: Double) -> String {
        let seconds = Int(max(0, remaining.rounded(.up)))
        return String(format: "%02d:%02d", seconds / 60, seconds % 60)
    }
}

@MainActor final class ReminderSettings: NSObject, NSTextFieldDelegate {
    let timer = NSStackView()
    let water = NSStackView()
    private let controls: ReminderControls
    private let timerMinutes = NSTextField()
    private let waterMinutes = NSTextField()
    private let serving = NSTextField()
    private var statistics: HydrationStatistics?
    private let nextWater = NSTextField(labelWithString: "")
    private var timerAction: ActionButton?
    private var reveal: ActionButton?

    init(controls: ReminderControls) {
        self.controls = controls
        super.init()
        let timerToggle = ActionButton("Ativar temporizador flutuante") { [weak self] in
            guard let self else { return }
            commitMinutes()
            controls.setTimerEnabled(!controls.timerEnabled)
        }
        let waterToggle = ActionButton("Ativar lembrete de hidratação") { [weak self] in
            guard let self else { return }
            commitMinutes()
            controls.setWaterEnabled(!controls.waterEnabled)
        }
        timerToggle.setButtonType(.switch)
        waterToggle.setButtonType(.switch)
        timerToggle.state = controls.timerEnabled ? .on : .off
        waterToggle.state = controls.waterEnabled ? .on : .off
        let action = ActionButton(controls.actionTitle) { [weak self] in
            self?.commitMinutes()
            self?.controls.showTimer()
            self?.controls.toggleTimer()
        }
        let show = ActionButton("Mostrar temporizador") { [weak self] in self?.controls.showTimer() }
        action.bezelStyle = .rounded
        show.bezelStyle = .rounded
        timerAction = action
        reveal = show
        let duration = numberRow("Duração em minutos", field: timerMinutes, value: controls.timerMinutes)
        let interval = numberRow("Intervalo em minutos", field: waterMinutes, value: controls.waterMinutes)
        let amount = numberRow("Volume por confirmação (mL)", field: serving, value: controls.servingML)
        let history = ActionButton("Estatísticas de hidratação…") { [weak self] in
            guard let self else { return }
            if statistics == nil { statistics = HydrationStatistics() }
            statistics?.show(controls.state, on: water.window?.screen)
        }
        history.bezelStyle = .rounded
        for (section, views) in [
            (timer, [timerToggle, duration, NSStackView(views: [action, show])] as [NSView]),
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
        let duration = Int(timerMinutes.currentEditor()?.string ?? timerMinutes.stringValue) ?? controls.timerMinutes
        let interval = Int(waterMinutes.currentEditor()?.string ?? waterMinutes.stringValue) ?? controls.waterMinutes
        controls.setMinutes(timer: duration, water: interval)
        timerMinutes.integerValue = controls.timerMinutes
        waterMinutes.integerValue = controls.waterMinutes
    }

    private func refreshStatus() {
        timerAction?.title = controls.actionTitle
        timerAction?.isEnabled = controls.timerEnabled
        reveal?.isEnabled = controls.timerEnabled
        statistics?.refresh(controls.state)
        let status = controls.waterStatus
        if nextWater.stringValue != status { nextWater.stringValue = status }
    }
}

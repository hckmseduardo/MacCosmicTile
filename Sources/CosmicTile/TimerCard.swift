import AppKit
import TileCore

extension ReminderTimer {
    var displayName: String { name ?? "Temporizador \(id)" }
}

@MainActor final class ReminderPanel: NSPanel {
    override var canBecomeKey: Bool { true }

    init(views: [NSView], width: CGFloat, height: CGFloat) {
        super.init(contentRect: NSRect(x: 0, y: 0, width: width, height: height),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        appearance = NSAppearance(named: .darkAqua)
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        hidesOnDeactivate = false
        becomesKeyOnlyIfNeeded = true
        hasShadow = true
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
        contentView = content
    }
}

@MainActor final class TimerCard: NSObject, NSTextFieldDelegate {
    private let id: Int
    private weak var controls: ReminderControls?
    private let heading: NSTextField
    private let clock = NSTextField(labelWithString: "")
    private let status = NSTextField(labelWithString: "")
    private let completion = NSStackView()
    private let feedback = NSTextField(labelWithString: "")
    private let name = NSTextField()
    private let minutes = NSTextField()
    private let link = NSTextField()
    private let progress = NSProgressIndicator()
    private var action: ActionButton!
    private var openLink: ActionButton!
    private var displayedCountdown: ReminderTimer.Countdown?
    private(set) var panel: ReminderPanel!

    init(timer: ReminderTimer, controls: ReminderControls) {
        id = timer.id
        self.controls = controls
        heading = NSTextField(labelWithString: timer.displayName)
        super.init()
        let hide = ActionButton("Ocultar") { [weak self] in
            guard let self else { return }
            self.controls?.changeTimer(id) { $0.hidden = true }
        }
        hide.keyEquivalent = String(UnicodeScalar(27))
        hide.keyEquivalentModifierMask = []
        heading.font = .systemFont(ofSize: 14, weight: .semibold)
        heading.lineBreakMode = .byTruncatingTail
        heading.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let header = NSStackView(views: [heading, hide])
        header.distribution = .equalSpacing
        clock.font = .monospacedDigitSystemFont(ofSize: 40, weight: .semibold)
        clock.setAccessibilityLabel("Tempo restante")
        status.textColor = .secondaryLabelColor
        openLink = ActionButton("Abrir link") { [weak self] in
            guard let self,
                  let url = self.controls?.state.timers.first(where: { $0.id == id })?.completionURL else { return }
            NSWorkspace.shared.open(url)
        }
        openLink.isHidden = true
        completion.addArrangedSubview(status)
        completion.addArrangedSubview(openLink)
        completion.orientation = .horizontal
        completion.alignment = .centerY
        completion.distribution = .equalSpacing
        completion.edgeInsets = NSEdgeInsets(top: 2, left: 8, bottom: 2, right: 8)
        completion.wantsLayer = true
        completion.layer?.cornerRadius = 6
        progress.isIndeterminate = false
        progress.maxValue = 1
        progress.controlSize = .small
        action = ActionButton("Iniciar") { [weak self] in
            guard let self else { return }
            commitMinutes()
            self.controls?.toggleTimer(id)
        }
        let reset = ActionButton("Zerar") { [weak self] in
            guard let self else { return }
            self.controls?.changeTimer(id) { $0.reset() }
        }
        name.stringValue = timer.name ?? ""
        name.placeholderString = "Temporizador \(timer.id)"
        name.cell?.usesSingleLineMode = true
        name.delegate = self
        name.setAccessibilityLabel("Nome do temporizador")
        name.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let nameLabel = NSTextField(labelWithString: "Nome")
        nameLabel.setContentHuggingPriority(.required, for: .horizontal)
        let nameRow = NSStackView(views: [nameLabel, name])
        minutes.integerValue = timer.minutes
        minutes.delegate = self
        minutes.setAccessibilityLabel("Duração em minutos")
        minutes.widthAnchor.constraint(equalToConstant: 52).isActive = true
        let duration = NSStackView(views: [NSTextField(labelWithString: "Duração (min)"), minutes, action, reset])
        let label = NSTextField(labelWithString: "URL ao terminar")
        link.stringValue = timer.link
        link.placeholderString = "https://"
        link.delegate = self
        link.setAccessibilityLabel(label.stringValue)
        link.widthAnchor.constraint(equalToConstant: 168).isActive = true
        let capture = ActionButton("Usar página atual") { [weak self] in self?.capturePage() }
        for button in [hide, action!, reset, capture, openLink!] { button.bezelStyle = .rounded }
        feedback.font = .systemFont(ofSize: 11)
        feedback.textColor = .systemOrange
        feedback.isHidden = true
        panel = ReminderPanel(views: [header, clock, progress, completion, nameRow, duration, label,
                                     NSStackView(views: [link, capture]), feedback], width: 354, height: 290)
        header.widthAnchor.constraint(equalToConstant: 322).isActive = true
        progress.widthAnchor.constraint(equalTo: header.widthAnchor).isActive = true
        completion.widthAnchor.constraint(equalTo: header.widthAnchor).isActive = true
        completion.heightAnchor.constraint(equalToConstant: 30).isActive = true
        nameRow.widthAnchor.constraint(equalTo: header.widthAnchor).isActive = true
        panel.contentView?.wantsLayer = true
        panel.contentView?.layer?.borderColor = NSColor.systemOrange.cgColor
        panel.isMovableByWindowBackground = true
        panel.title = heading.stringValue
        panel.setAccessibilityLabel(heading.stringValue)
    }

    func refresh(_ timer: ReminderTimer, now: Double) -> Bool {
        let remaining = timer.remaining(at: now)
        let finished = timer.countdown == .finished
        let justFinished = finished && displayedCountdown != .finished
        if finished != (displayedCountdown == .finished) {
            completion.layer?.backgroundColor = finished
                ? NSColor(srgbRed: 0.30, green: 0.17, blue: 0.07, alpha: 1).cgColor : nil
            panel.contentView?.layer?.borderWidth = finished ? 3 : 0
            status.font = .systemFont(ofSize: finished ? 14 : 13, weight: finished ? .bold : .regular)
            status.textColor = finished ? .systemOrange : .secondaryLabelColor
        }
        displayedCountdown = timer.countdown
        let displayName = timer.displayName
        if panel.title != displayName {
            heading.stringValue = displayName
            panel.title = displayName
            panel.setAccessibilityLabel(displayName)
        }
        clock.stringValue = ReminderControls.clockText(remaining)
        heading.textColor = finished ? .systemOrange : .systemCyan
        clock.textColor = heading.textColor
        progress.doubleValue = timer.length > 0 ? min(1, remaining / timer.length) : 1
        let (title, description) = switch timer.countdown {
        case .idle: ("Iniciar", "Pronto para iniciar")
        case .running: ("Pausar", "Em andamento")
        case .paused: ("Retomar", "Em pausa")
        case .finished: ("Reiniciar", "Tempo esgotado")
        }
        action.title = title
        status.stringValue = description
        openLink.isHidden = timer.completionURL == nil
        return justFinished
    }

    func controlTextDidChange(_ notification: Notification) {
        guard let field = notification.object as? NSTextField else { return }
        let text = field.currentEditor()?.string ?? field.stringValue
        if field === name {
            let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
            controls?.changeTimer(id) { $0.name = value.isEmpty ? nil : value }
        } else if field === link {
            updateLink(text)
        }
    }

    func controlTextDidEndEditing(_ notification: Notification) {
        if notification.object as? NSTextField === minutes {
            commitMinutes()
        } else if notification.object as? NSTextField === name {
            name.stringValue = controls?.state.timers.first { $0.id == id }?.name ?? ""
        } else if notification.object as? NSTextField === link {
            updateLink(link.stringValue)
        }
    }

    private func commitMinutes() {
        let text = minutes.currentEditor()?.string ?? minutes.stringValue
        let previous = controls?.state.timers.first { $0.id == id }?.minutes ?? 5
        let value = ReminderControls.validMinutes(Int(text.trimmingCharacters(in: .whitespaces)) ?? previous)
        controls?.changeTimer(id) { $0.minutes = value }
        minutes.integerValue = value
    }

    private func updateLink(_ text: String) {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        controls?.changeTimer(id) { $0.link = value }
        showFeedback(value.isEmpty || ReminderTimer.webURL(value) != nil ? "" : "Informe uma URL http:// ou https://.")
    }

    private func capturePage() {
        guard let url = controls?.currentBrowserURL() else {
            showFeedback("Página indisponível. Cole o endereço acima.")
            return
        }
        panel.makeFirstResponder(nil)
        link.stringValue = url.absoluteString
        updateLink(url.absoluteString)
    }

    private func showFeedback(_ text: String) {
        feedback.stringValue = text
        feedback.isHidden = text.isEmpty
    }
}

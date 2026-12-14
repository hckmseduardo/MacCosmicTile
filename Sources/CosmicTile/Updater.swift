import AppKit
import TileCore

@MainActor final class Updater {
    static var currentVersion: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.4.10" }
    private let service = UpdateService()
    private let defaults: UserDefaults
    init(defaults: UserDefaults = .standard) { self.defaults = defaults }
    private var flow = UpdateFlow()
    private var timer: Timer?
    private var candidate: UpdateCandidate?
    private var installation: Task<Void, Never>?
    var onChange: (() -> Void)?
    var beforePrompt: (() -> Void)?
    var automaticChecks: Bool {
        get { defaults.object(forKey: "updates.automatic") as? Bool ?? true }
        set {
            defaults.set(newValue, forKey: "updates.automatic")
            if !newValue { defaults.removeObject(forKey: "updates.autoInstall") }
            scheduleDailyCheck()
            onChange?()
        }
    }
    var automaticInstall: Bool {
        get { automaticChecks && defaults.bool(forKey: "updates.autoInstall") }
        set {
            if newValue { defaults.set(true, forKey: "updates.automatic") }
            defaults.set(newValue, forKey: "updates.autoInstall")
            onChange?()
        }
    }
    var status: String {
        if flow.isDownloading { return "Preparando atualização…" }
        if flow.isChecking { return "Verificando atualizações…" }
        if let candidate { return "Atualização disponível: \(candidate.tag)…" }
        return "Verificar atualizações…"
    }
    // Relaunch and wake both use the same saved deadline as a running app.
    func start() { scheduleDailyCheck(minimumDelay: 10) }

    private func scheduleDailyCheck(minimumDelay: TimeInterval = 0.1) {
        timer?.invalidate()
        timer = nil
        guard automaticChecks else { return }
        let delay = DailyUpdateCheck.remaining(last: defaults.double(forKey: "updates.lastCheck"),
                                               now: Date().timeIntervalSince1970)
        timer = Timer.scheduledTimer(withTimeInterval: max(minimumDelay, delay), repeats: false) { [weak self] _ in
            Task { @MainActor in self?.check(manual: false) }
        }
    }

    func check(manual: Bool, immediately: Bool = false) {
        let now = Date().timeIntervalSince1970
        if !manual {
            guard automaticChecks else { return }
            if !immediately && DailyUpdateCheck.remaining(last: defaults.double(forKey: "updates.lastCheck"), now: now) > 0 {
                scheduleDailyCheck()
                return
            }
        }
        guard flow.beginCheck() else {
            if !manual { scheduleDailyCheck(minimumDelay: 60) }
            return
        }
        defaults.set(now, forKey: "updates.lastCheck")
        scheduleDailyCheck()
        candidate = nil
        onChange?()
        Task { [weak self] in
            guard let self else { return }
            do {
                let result = try await service.check(current: Self.currentVersion)
                flow.completeCheck(result)
                guard let result else {
                    onChange?()
                    if manual { showMessage("Nenhuma atualização disponível", "Você já está na versão mais recente compatível com este Mac. Versão instalada: \(Self.currentVersion).") }
                    return
                }
                let ignored = defaults.string(forKey: "updates.ignoredTag")
                switch UpdateAction.forRelease(manual: manual, checks: automaticChecks, autoInstall: automaticInstall, skipped: result.isSuppressed(by: ignored)) {
                case .skip:
                    flow.finish(); onChange?()
                case .ask:
                    candidate = result; onChange?()
                    offer(result)
                case .install: install(automatically: true)
                }
            } catch {
                flow.finish(); onChange?()
                if manual { showMessage("Não foi possível verificar atualizações", error.localizedDescription) }
            }
        }
    }
    func prepareToQuit() -> NSApplication.TerminateReply {
        guard let installation else { return .terminateNow }
        installation.cancel()
        Task {
            await installation.value
            NSApp.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }

    private func offer(_ candidate: UpdateCandidate) {
        beforePrompt?()
        let alert = NSAlert()
        alert.messageText = "CosmicTile \(candidate.tag) está disponível"
        let megabytes = String(format: "%.1f", Double(candidate.size) / 1_048_576)
        alert.informativeText = "Versão instalada: \(Self.currentVersion) · Download: \(megabytes) MB\n\n\(UpdateNotes.summary(candidate.notes))\n\nO CosmicTile verificará o download, instalará a atualização no mesmo local e reabrirá."
        alert.addButton(withTitle: "Instalar e reiniciar")
        alert.addButton(withTitle: "Lembrar depois")
        alert.addButton(withTitle: "Ignorar esta versão")
        alert.addButton(withTitle: "Notas da versão")
        alert.buttons[0].keyEquivalent = ""
        alert.buttons[1].keyEquivalent = "\r"
        NSApp.activate()
        let response = alert.runModal()
        guard response == .alertFirstButtonReturn else {
            _ = flow.respond(approved: false)
            if response == .alertThirdButtonReturn, !candidate.isSuppressed(by: defaults.string(forKey: "updates.ignoredTag")) {
                defaults.set(candidate.tag, forKey: "updates.ignoredTag")
            }
            if response.rawValue == NSApplication.ModalResponse.alertFirstButtonReturn.rawValue + 3 {
                NSWorkspace.shared.open(candidate.releasePage)
            }
            if candidate.isSuppressed(by: defaults.string(forKey: "updates.ignoredTag")) {
                self.candidate = nil
            }
            onChange?(); return
        }
        install(automatically: false)
    }

    private func install(automatically: Bool) {
        guard let authorized = flow.respond(approved: true) else { return }
        onChange?()
        installation = Task { [weak self] in
            guard let self else { return }
            let installer = UpdateInstaller(installed: Bundle.main.bundleURL)
            do {
                try installer.begin()
                do {
                    try await service.download(authorized, to: installer.archive)
                    try Task.checkCancellation()
                    try await Task.detached(priority: .userInitiated) {
                        try installer.prepare(for: authorized.tag)
                    }.value
                    try Task.checkCancellation()
                    guard !automatically || automaticInstall else { throw CancellationError() }
                    try installer.startHelper(waitingFor: ProcessInfo.processInfo.processIdentifier)
                } catch {
                    installer.cleanUp()
                    throw error
                }
                if automatically {
                    // If startup rolls back, a manual check can retry this version.
                    defaults.set(authorized.tag, forKey: "updates.ignoredTag")
                }
                installation = nil
                NSApp.terminate(nil)
            } catch {
                installation = nil
                flow.finish(); onChange?()
                if !(error is CancellationError) && !Task.isCancelled { showMessage("Não foi possível instalar a atualização", error.localizedDescription) }
            }
        }
    }
    private func showMessage(_ title: String, _ message: String) {
        beforePrompt?()
        let alert = NSAlert(); alert.messageText = title; alert.informativeText = message
        alert.addButton(withTitle: "OK"); NSApp.activate(); alert.runModal()
    }
}

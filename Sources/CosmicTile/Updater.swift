import AppKit
import TileCore

@MainActor final class Updater {
    static var currentVersion: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.4.6" }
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
    func start() {
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(10))
            self?.check(manual: false)
        }
        timer = Timer.scheduledTimer(withTimeInterval: 3600, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.check(manual: false) }
        }
    }
    func check(manual: Bool, immediately: Bool = false) {
        if !manual {
            let last = defaults.double(forKey: "updates.lastCheck")
            guard automaticChecks, immediately || Date().timeIntervalSince1970 - last >= 24 * 3600 else { return }
        }
        guard flow.beginCheck() else { return }
        defaults.set(Date().timeIntervalSince1970, forKey: "updates.lastCheck")
        onChange?()
        Task { [weak self] in
            guard let self else { return }
            do {
                let result = try await service.check(current: Self.currentVersion)
                candidate = result; flow.completeCheck(result); onChange?()
                guard let result else {
                    if manual { showMessage("Nenhuma atualização disponível", "Você já está na versão mais recente compatível com este Mac. Versão instalada: \(Self.currentVersion).") }
                    return
                }
                let ignored = defaults.string(forKey: "updates.ignoredTag")
                switch UpdateAction.forRelease(manual: manual, checks: automaticChecks, autoInstall: automaticInstall, skipped: ignored == result.tag) {
                case .skip: flow.finish()
                case .ask: offer(result)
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
        alert.addButton(withTitle: "Mais tarde")
        alert.addButton(withTitle: "Notas da versão")
        alert.buttons[0].keyEquivalent = ""
        alert.buttons[1].keyEquivalent = "\r"
        NSApp.activate()
        let response = alert.runModal()
        guard response == .alertFirstButtonReturn else {
            _ = flow.respond(approved: false)
            if response == .alertSecondButtonReturn { defaults.set(candidate.tag, forKey: "updates.ignoredTag") }
            if response == .alertThirdButtonReturn { NSWorkspace.shared.open(candidate.releasePage) }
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

import AppKit
import TileCore

@MainActor final class FrameAnimator {
    struct Move {
        let id: Int
        let element: AXUIElement
        let from: CGRect
        let to: CGRect
    }

    private(set) var current: [Int: CGRect] = [:]
    private(set) var isRunning = false
    var onProgress: (([Int: CGRect]) -> Void)?
    var onFinished: (([Int: Bool]) -> Void)?

    private var moves: [Move] = []
    private var started = Date()
    private var timer: Timer?
    private var reduceMotion = false

    func start(_ moves: [Move], reduceMotion: Bool) {
        cancel()
        self.moves = moves
        self.reduceMotion = reduceMotion
        current = Dictionary(moves.map { ($0.id, $0.from) }, uniquingKeysWith: { _, latest in latest })
        guard !moves.isEmpty else {
            onFinished?([:])
            return
        }
        if reduceMotion || moves.allSatisfy({ nearlyEqual($0.from, $0.to) }) {
            apply(progress: 1)
            finish()
            return
        }
        isRunning = true
        started = Date()
        timer = Timer.scheduledTimer(withTimeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
        tick()
    }

    func cancel() {
        timer?.invalidate()
        timer = nil
        isRunning = false
        moves = []
    }

    private func tick() {
        let progress = FrameMotion.progress(elapsed: Date().timeIntervalSince(started), reduceMotion: reduceMotion)
        apply(progress: progress)
        if progress >= 1 { finish() }
    }

    private func apply(progress: Double) {
        var frames: [Int: CGRect] = [:]
        var results: [Int: Bool] = [:]
        for move in moves {
            let frame = progress >= 1 ? move.to : FrameMotion.interpolate(move.from, move.to, progress: progress)
            let ok = Accessibility.setFrame(frame, of: move.element)
            results[move.id] = ok
            frames[move.id] = Accessibility.frame(move.element) ?? frame
        }
        current = frames
        lastResults = results
        onProgress?(frames)
    }

    private var lastResults: [Int: Bool] = [:]

    private func finish() {
        timer?.invalidate()
        timer = nil
        isRunning = false
        let results = lastResults
        moves = []
        onFinished?(results)
    }

    private func nearlyEqual(_ a: CGRect, _ b: CGRect) -> Bool {
        abs(a.minX - b.minX) < 1 && abs(a.minY - b.minY) < 1 && abs(a.width - b.width) < 1 && abs(a.height - b.height) < 1
    }
}

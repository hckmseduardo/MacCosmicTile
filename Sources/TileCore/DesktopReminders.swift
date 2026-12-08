/// The caller supplies elapsed time from a continuous, monotonic clock.
public struct DesktopReminders {
    public enum Countdown: Equatable {
        case idle, running(deadline: Double), paused(remaining: Double), finished
    }

    public private(set) var countdown = Countdown.idle
    public private(set) var timerLength: Double = 0
    public private(set) var timerAlert = false
    public private(set) var waterAlert = false
    public private(set) var waterDue: Double?
    private var waterInterval: Double?

    public init() {}

    public func timerRemaining(at now: Double, duration: Double) -> Double {
        switch countdown {
        case .idle: duration
        case .running(let deadline): max(0, deadline - now)
        case .paused(let remaining): remaining
        case .finished: 0
        }
    }

    public mutating func toggleTimer(at now: Double, duration: Double) {
        switch countdown {
        case .idle, .finished:
            timerLength = duration
            timerAlert = false
            countdown = .running(deadline: now + duration)
        case .running(let deadline):
            if now >= deadline { finishTimer() }
            else { countdown = .paused(remaining: deadline - now) }
        case .paused(let remaining):
            countdown = .running(deadline: now + remaining)
        }
    }

    public mutating func resetTimer() {
        countdown = .idle
        timerLength = 0
        timerAlert = false
    }

    public mutating func setWaterInterval(_ interval: Double?, at now: Double) {
        guard waterInterval != interval else { return }
        waterInterval = interval
        waterDue = interval.map { now + $0 }
        waterAlert = false
    }

    public mutating func update(at now: Double) {
        if case .running(let deadline) = countdown, now >= deadline { finishTimer() }
        if let due = waterDue, let interval = waterInterval, now >= due {
            waterAlert = true
            // Missed intervals produce one alert and maintain the original cadence.
            waterDue = now + interval - (now - due).truncatingRemainder(dividingBy: interval)
        }
    }

    public mutating func dismissTimer() { timerAlert = false }
    public mutating func dismissWater() { waterAlert = false }

    private mutating func finishTimer() {
        countdown = .finished
        timerAlert = true
    }
}

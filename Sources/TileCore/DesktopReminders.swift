import Foundation

/// Deadlines use seconds since the Unix epoch so they can be restored after reboot.
public struct DesktopReminders: Codable, Equatable {
    public enum Countdown: Codable, Equatable {
        case idle, running(deadline: Double), paused(remaining: Double), finished
    }

    public private(set) var countdown = Countdown.idle
    public private(set) var timerLength: Double = 0
    public var timerHidden = false
    public private(set) var timerAlert = false
    public private(set) var waterAlert = false
    public private(set) var lastWaterNotification: Double?
    public private(set) var waterDue: Double?
    private var waterInterval: Double?

    public struct Drink: Codable, Equatable {
        public let confirmedAt: Date
        public let milliliters: Int
    }

    // Earlier reminder snapshots have no drink history.
    private var recordedDrinks: [Drink]?
    public var drinks: [Drink] { recordedDrinks ?? [] }

    public func waterTotals(at date: Date, calendar: Calendar = .current) -> (today: Int, week: Int, all: Int) {
        let today = calendar.startOfDay(for: date)
        let week = calendar.date(byAdding: .day, value: -6, to: today)!
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: today)!
        var totals = (today: 0, week: 0, all: 0)
        for drink in drinks {
            totals.all += drink.milliliters
            if (week..<tomorrow).contains(drink.confirmedAt) { totals.week += drink.milliliters }
            if (today..<tomorrow).contains(drink.confirmedAt) { totals.today += drink.milliliters }
        }
        return totals
    }

    public init() {}

    public mutating func restore(timerEnabled: Bool, waterInterval interval: Double?, at now: Double) {
        if !timerEnabled || !(0 ... 999 * 60).contains(timerLength) { resetTimer() }
        if !timerEnabled { timerHidden = false }
        // Bound the first interval if the clock moved backwards between launches.
        switch countdown {
        case .running(let deadline):
            countdown = .running(deadline: min(deadline, now + timerLength))
        case .paused(let remaining):
            countdown = .paused(remaining: max(0, min(remaining, timerLength)))
        case .idle, .finished: break
        }
        setWaterInterval(interval, at: now)
        waterDue = interval.map { min(waterDue ?? now + $0, now + $0) }
        update(at: now)
    }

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
            lastWaterNotification = now
            // Missed intervals produce one alert and maintain the original cadence.
            waterDue = now + interval - (now - due).truncatingRemainder(dividingBy: interval)
        }
    }

    public mutating func dismissTimer() { timerAlert = false }
    public mutating func confirmWater(at date: Date, milliliters: Int) {
        guard waterAlert, (1...5000).contains(milliliters) else { return }
        if recordedDrinks == nil { recordedDrinks = [] }
        recordedDrinks?.append(Drink(confirmedAt: date, milliliters: milliliters))
        dismissWater()
    }

    public mutating func dismissWater() { waterAlert = false }

    private mutating func finishTimer() {
        countdown = .finished
        timerAlert = true
    }
}

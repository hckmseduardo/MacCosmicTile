import Foundation

/// Deadlines use seconds since the Unix epoch so they can be restored after reboot.
public struct DesktopReminders: Codable, Equatable {
    public var timers: [ReminderTimer] = []
    private var legacyTimer: LegacyTimer?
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

    private enum CodingKeys: String, CodingKey {
        case timers, waterAlert, lastWaterNotification, waterDue, waterInterval, recordedDrinks
    }

    private struct LegacyTimer: Decodable, Equatable {
        var countdown: ReminderTimer.Countdown
        var timerLength: Double
        var timerHidden: Bool
        var timerAlert: Bool
    }

    public init() {}

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        if let timers = try values.decodeIfPresent([ReminderTimer].self, forKey: .timers) {
            self.timers = timers
        } else {
            legacyTimer = try? LegacyTimer(from: decoder)
        }
        waterAlert = try values.decodeIfPresent(Bool.self, forKey: .waterAlert) ?? false
        lastWaterNotification = try values.decodeIfPresent(Double.self, forKey: .lastWaterNotification)
        waterDue = try values.decodeIfPresent(Double.self, forKey: .waterDue)
        waterInterval = try values.decodeIfPresent(Double.self, forKey: .waterInterval)
        recordedDrinks = try values.decodeIfPresent([Drink].self, forKey: .recordedDrinks)
    }

    @discardableResult
    public mutating func addTimer(minutes: Int = 5) -> Int {
        let id = (timers.lazy.map(\.id).max() ?? 0) + 1
        timers.append(ReminderTimer(id: id, minutes: minutes))
        return id
    }

    @discardableResult
    public mutating func restore(legacyTimerMinutes: Int?, waterInterval interval: Double?, at now: Double) -> [URL] {
        if let legacyTimerMinutes, let legacyTimer {
            var timer = ReminderTimer(id: 1, minutes: legacyTimerMinutes)
            timer.countdown = legacyTimer.countdown
            timer.length = legacyTimer.timerLength
            timer.hidden = legacyTimer.timerHidden && !legacyTimer.timerAlert
            timers.append(timer)
        }
        legacyTimer = nil
        for index in timers.indices { timers[index].restore(at: now) }
        setWaterInterval(interval, at: now)
        waterDue = interval.map { min(waterDue ?? now + $0, now + $0) }
        return update(at: now)
    }

    public mutating func setWaterInterval(_ interval: Double?, at now: Double) {
        guard waterInterval != interval else { return }
        waterInterval = interval
        waterDue = interval.map { now + $0 }
        waterAlert = false
    }

    @discardableResult
    public mutating func update(at now: Double) -> [URL] {
        var links: [URL] = []
        for index in timers.indices {
            if timers[index].finishIfDue(at: now), let link = timers[index].url { links.append(link) }
        }
        if let due = waterDue, let interval = waterInterval, now >= due {
            waterAlert = true
            lastWaterNotification = now
            // Missed intervals produce one alert and maintain the original cadence.
            waterDue = now + interval - (now - due).truncatingRemainder(dividingBy: interval)
        }
        return links
    }

    public mutating func confirmWater(at date: Date, milliliters: Int) {
        guard waterAlert, (1...5000).contains(milliliters) else { return }
        if recordedDrinks == nil { recordedDrinks = [] }
        recordedDrinks?.append(Drink(confirmedAt: date, milliliters: milliliters))
        dismissWater()
    }

    public mutating func dismissWater() { waterAlert = false }
}

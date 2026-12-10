import Foundation
import Testing
@testable import TileCore

@Test func countdownPausesAndRunsOnlyOneCompletionAlert() {
    var reminders = DesktopReminders()
    reminders.toggleTimer(at: 0, duration: 60)
    reminders.toggleTimer(at: 12.25, duration: 60)
    reminders.update(at: 120)
    #expect(reminders.timerRemaining(at: 120, duration: 180) == 47.75)
    reminders.toggleTimer(at: 120, duration: 180)
    reminders.update(at: 167.75)
    #expect(reminders.countdown == .finished)
    #expect(reminders.timerAlert)
    reminders.dismissTimer()
    reminders.update(at: 200)
    #expect(!reminders.timerAlert)
    reminders.toggleTimer(at: 200, duration: 180)
    #expect(reminders.countdown == .running(deadline: 380))
    reminders.resetTimer()
    reminders.update(at: 400)
    #expect(reminders.countdown == .idle && !reminders.timerAlert)
}

@Test func waterRemindersKeepTheirCadenceWithoutAffectingTheTimer() {
    var reminders = DesktopReminders()
    reminders.setWaterInterval(60, at: 10)
    reminders.toggleTimer(at: 10, duration: 60)
    reminders.update(at: 200)
    #expect(reminders.timerAlert && reminders.waterAlert)
    #expect(reminders.waterDue == 250)
    reminders.dismissWater()
    reminders.setWaterInterval(60, at: 210)
    #expect(reminders.timerAlert && !reminders.waterAlert)
    #expect(reminders.waterDue == 250)
    reminders.update(at: 250)
    #expect(reminders.waterAlert)
    reminders.setWaterInterval(300, at: 270)
    #expect(reminders.waterDue == 570 && !reminders.waterAlert)
    reminders.setWaterInterval(nil, at: 280)
    reminders.update(at: 600)
    #expect(reminders.waterDue == nil && !reminders.waterAlert && reminders.timerAlert)
}

private func reopen(_ state: DesktopReminders, at now: Double, timerEnabled: Bool = true,
                    interval: Double? = 60) throws -> DesktopReminders {
    let saved = try JSONEncoder().encode(state)
    var restored = try JSONDecoder().decode(DesktopReminders.self, from: saved)
    restored.restore(timerEnabled: timerEnabled, waterInterval: interval, at: now)
    return restored
}

@Test func relaunchCountsTimeOfflineAndCoalescesOverdueAlerts() throws {
    let start = 1_800_000_000.0
    var state = DesktopReminders()
    state.setWaterInterval(60, at: start)
    state.toggleTimer(at: start, duration: 120)
    state.timerHidden = true

    state = try reopen(state, at: start + 90)
    #expect(state.timerRemaining(at: start + 90, duration: 180) == 30)
    #expect(state.timerLength == 120)
    #expect(state.timerHidden && state.waterAlert && !state.timerAlert)
    #expect(state.lastWaterNotification == start + 90)
    #expect(state.waterDue == start + 120)
    state.dismissWater()
    #expect(try reopen(state, at: start + 91) == state)

    let overdue = start + 6090
    state = try reopen(state, at: overdue)
    #expect(state.timerAlert && state.waterAlert && state.countdown == .finished)
    #expect(state.waterDue == overdue + 30 && state.lastWaterNotification == overdue)
    #expect(try reopen(state, at: overdue) == state)
    state.dismissWater()
    state.dismissTimer()
    #expect(try reopen(state, at: overdue + 1) == state)
}

@Test func pauseResetAndConfigurationSurviveRelaunch() throws {
    let start = 1_800_000_000.0
    // Old preferences have no runtime snapshot. Start an enabled water schedule once.
    var state = try reopen(DesktopReminders(), at: start)
    #expect(state.countdown == .idle && state.waterDue == start + 60)
    state.toggleTimer(at: start, duration: 60)
    state.toggleTimer(at: start + 15, duration: 60)
    let later = start + 1440
    state = try reopen(state, at: later, interval: 180)
    #expect(state.countdown == .paused(remaining: 45))
    #expect(state.waterDue == later + 180 && !state.waterAlert && !state.timerAlert)
    state.toggleTimer(at: later, duration: 120)
    #expect(state.countdown == .running(deadline: later + 45))
    let disabled = try reopen(state, at: later + 600, timerEnabled: false, interval: nil)
    #expect(disabled.countdown == .idle && disabled.waterDue == nil)
    #expect(!disabled.waterAlert && !disabled.timerAlert)
    state.resetTimer()
    #expect(try reopen(state, at: later).countdown == .idle)
}

@Test func onlyExplicitConfirmationRecordsOneDrinkAcrossRelaunch() throws {
    let old = #"{"countdown":{"idle":{}},"timerLength":0,"timerHidden":false,"timerAlert":false,"waterAlert":false}"#
    var state = try JSONDecoder().decode(DesktopReminders.self, from: Data(old.utf8))
    #expect(state.drinks.isEmpty)
    let start = 1_800_000_000.0
    state.setWaterInterval(60, at: start)
    state.update(at: start + 60)
    state.dismissWater()
    let firstClick = Date(timeIntervalSince1970: start + 135)
    state.confirmWater(at: firstClick, milliliters: 250)
    #expect(state.drinks.isEmpty)

    state.update(at: start + 120)
    state.confirmWater(at: firstClick, milliliters: 250)
    state.confirmWater(at: firstClick, milliliters: 400)
    state = try reopen(state, at: start + 140)
    #expect(!state.waterAlert && state.waterDue == start + 180)
    state.update(at: start + 180)
    state.confirmWater(at: Date(timeIntervalSince1970: start + 180), milliliters: 400)
    #expect(state.drinks.map(\.milliliters) == [250, 400])
    #expect(state.drinks.first?.confirmedAt == firstClick)
}

@Test func waterTotalsUseLocalCalendarDaysThroughDaylightSavingTime() throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = try #require(TimeZone(identifier: "America/New_York"))
    func date(_ day: Int, _ hour: Int) throws -> Date {
        try #require(calendar.date(from: DateComponents(year: 2026, month: 3, day: day, hour: hour)))
    }
    let now = try date(10, 1)
    var state = DesktopReminders()
    state.setWaterInterval(60, at: 0)
    for (day, hour, ml) in [(3, 23, 100), (4, 0, 200), (9, 23, 300), (10, 0, 400)] {
        let at = try date(day, hour)
        state.update(at: at.timeIntervalSince1970)
        state.confirmWater(at: at, milliliters: ml)
    }
    let totals = state.waterTotals(at: now, calendar: calendar)
    #expect(totals.today == 400 && totals.week == 900 && totals.all == 1000)
}

@Test func hydrationChartsUseCalendarPeriodsAndRecordedVolumes() throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = try #require(TimeZone(identifier: "America/New_York"))
    let iso = ISO8601DateFormatter()
    func date(_ text: String) -> Date { iso.date(from: text)! }
    var state = DesktopReminders()
    for (text, ml) in [("2024-02-29T05:00:00Z", 200), ("2024-03-01T05:00:00Z", 100),
                       ("2024-11-03T05:30:00Z", 250), ("2024-11-03T06:30:00Z", 350)] {
        state.setWaterInterval(60, at: 0)
        state.update(at: date(text).timeIntervalSince1970)
        state.confirmWater(at: date(text), milliliters: ml)
    }
    let month = HydrationPeriod.month.interval(containing: date("2024-02-15T12:00:00Z"), calendar: calendar)
    let totals = HydrationPeriod.month.buckets(for: state.drinks, in: month, calendar: calendar)
    #expect(totals.count == 29 && totals.last == 200 && totals.reduce(0, +) == 200)
    let week = HydrationPeriod.week.interval(containing: month.upperBound, calendar: calendar)
    #expect(HydrationPeriod.week.buckets(for: state.drinks, in: week, calendar: calendar) == [0, 0, 0, 200, 100, 0, 0])
    let day = HydrationPeriod.day.interval(containing: date("2024-11-03T18:00:00Z"), calendar: calendar)
    let hours = HydrationPeriod.day.buckets(for: state.drinks, in: day, calendar: calendar)
    #expect(hours.count == 24 && hours[1] == 600 && hours.reduce(0, +) == 600)
}

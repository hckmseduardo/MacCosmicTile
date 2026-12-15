import Foundation
import Testing
@testable import TileCore

private func decode(_ state: DesktopReminders) throws -> DesktopReminders {
    try JSONDecoder().decode(DesktopReminders.self, from: JSONEncoder().encode(state))
}

@Test func timersFinishIndependentlyAndOfferTheirOwnLinks() throws {
    let start = 1_800_000_000.0
    var state = DesktopReminders()
    state.addTimer(minutes: 1)
    state.addTimer(minutes: 2)
    state.addTimer(minutes: 3)
    let links = ["https://example.org/tasks?view=day#next", "https://example.com/second", "file:///tmp/test"]
    for index in state.timers.indices {
        state.timers[index].link = links[index]
        state.timers[index].toggle(at: start)
        state.timers[index].hidden = true
    }
    state.timers[0].name = "Revisão do projeto"
    state.timers[1].name = "Pausa"
    state.timers[1].toggle(at: start + 15)

    #expect(state.timers.allSatisfy { $0.completionURL == nil })
    state.update(at: start + 60)
    #expect(state.timers.map { $0.completionURL?.absoluteString } == [links[0], nil, nil])
    #expect(state.timers.map(\.hidden) == [false, true, true])
    #expect(state.timers[0].countdown == .finished)
    #expect(state.timers[1].countdown == .paused(remaining: 105))

    state.timers[0].hidden = true
    state = try decode(state)
    state.restore(legacyTimerMinutes: nil, waterInterval: nil, at: start + 700)
    #expect(state.timers.map(\.name) == ["Revisão do projeto", "Pausa", nil])
    #expect(state.timers.map(\.hidden) == [true, true, false])
    #expect(state.timers[2].countdown == .finished)
    #expect(state.timers[2].completionURL == nil)
    #expect(state.timers[1].remaining(at: start + 700) == 105)
    state.timers[1].toggle(at: start + 700)
    state.update(at: start + 805)
    #expect(state.timers[1].completionURL?.absoluteString == links[1])

    state.timers[0].toggle(at: start + 900)
    state.timers[1].reset()
    #expect(state.timers.allSatisfy { $0.completionURL == nil })
    state.update(at: start + 960)
    #expect(state.timers[0].completionURL?.absoluteString == links[0])
    #expect(state.timers[1].countdown == .idle)
    #expect(state.timers[1].link == links[1])
}

@Test func relaunchShowsAnOverdueTimerWithItsLinkAndPreservesTheWaterSchedule() throws {
    let start = 1_800_000_000.0
    var state = DesktopReminders()
    state.setWaterInterval(60, at: start)
    state.addTimer(minutes: 2)
    state.timers[0].link = "https://example.org/"
    state.timers[0].toggle(at: start)
    state.timers[0].hidden = true
    state = try decode(state)
    state.restore(legacyTimerMinutes: nil, waterInterval: 60, at: start + 90)
    #expect(state.timers[0].remaining(at: start + 90) == 30)
    #expect(state.timers[0].hidden && state.waterAlert)
    #expect(state.waterDue == start + 120)
    state.dismissWater()
    state = try decode(state)
    let overdue = start + 6090
    state.restore(legacyTimerMinutes: nil, waterInterval: 60, at: overdue)
    #expect(!state.timers[0].hidden && state.waterAlert && state.timers[0].countdown == .finished)
    #expect(state.timers[0].completionURL?.absoluteString == state.timers[0].link)
    #expect(state.waterDue == overdue + 30 && state.lastWaterNotification == overdue)
    state = try decode(state)
    state.restore(legacyTimerMinutes: nil, waterInterval: 60, at: overdue)
    #expect(state.timers[0].completionURL?.absoluteString == state.timers[0].link)
    state.setWaterInterval(nil, at: overdue)
    #expect(state.waterDue == nil && !state.waterAlert && state.timers[0].countdown == .finished)
}

@Test func restoresLegacySingleTimerWithItsOriginalDurationAndVisibility() throws {
    let old = #"{"countdown":{"running":{"deadline":220}},"timerLength":120,"timerHidden":true,"timerAlert":false,"waterAlert":false}"#
    var state = try JSONDecoder().decode(DesktopReminders.self, from: Data(old.utf8))
    state.restore(legacyTimerMinutes: 4, waterInterval: nil, at: 200)
    #expect(state.timers.count == 1)
    #expect(state.timers.first?.minutes == 4)
    #expect(state.timers.first?.remaining(at: 200) == 20)
    #expect(state.timers.first?.hidden == true)
    state.update(at: 221)
    #expect(state.timers.first?.hidden == false)
    #expect(state.timers.first?.countdown == .finished)
    state.timers.removeAll()
    state = try decode(state)
    state.restore(legacyTimerMinutes: 4, waterInterval: nil, at: 230)
    #expect(state.timers.isEmpty)
}

@Test func completionLinksRequireAnExplicitWebAddress() {
    for text in ["javascript:alert(1)", "file:///tmp/test", "https:///example.org", "https://a@b.test",
                 "https://example.org/a b", "https://example.org/\u{0}", "example.org"] {
        #expect(ReminderTimer.webURL(text) == nil)
    }
    #expect(ReminderTimer.webURL(" https://example.org/page?q=1#tag ")?.host == "example.org")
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
    state = try decode(state)
    state.restore(legacyTimerMinutes: nil, waterInterval: 60, at: start + 140)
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

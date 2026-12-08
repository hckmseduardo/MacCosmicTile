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

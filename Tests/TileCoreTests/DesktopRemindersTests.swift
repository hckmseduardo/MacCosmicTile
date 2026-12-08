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

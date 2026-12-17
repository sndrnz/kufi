import Foundation
import Testing
@testable import KufiCore

private func calendar(_ timeZone: String = "Europe/Zurich") -> Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: timeZone)!
    return calendar
}

/// "2026-12-17 08:00" in the calendar's time zone. 17 December 2026 is a Thursday.
private func date(_ text: String, _ calendar: Calendar = calendar()) -> Date {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.calendar = calendar
    formatter.timeZone = calendar.timeZone
    formatter.dateFormat = "yyyy-MM-dd HH:mm"
    return formatter.date(from: text)!
}

private let everyDay = Set(1...7)

@Suite struct QuietHoursTests {
    private let standard = QuietHours.standard

    private func quietUntil(_ text: String, _ hours: QuietHours = .standard) -> Date? {
        hours.quietUntil(at: date(text), calendar: calendar())
    }

    @Test func boundariesOnAWorkday() {
        #expect(quietUntil("2026-12-17 00:00") == date("2026-12-17 08:00"))
        #expect(quietUntil("2026-12-17 07:59") == date("2026-12-17 08:00"))
        #expect(quietUntil("2026-12-17 08:00") == nil)
        #expect(quietUntil("2026-12-17 16:59") == nil)
        #expect(quietUntil("2026-12-17 17:00") == date("2026-12-18 08:00"))
    }

    @Test func quietOverTheWeekend() {
        #expect(quietUntil("2026-12-18 17:00") == date("2026-12-21 08:00"))
        #expect(quietUntil("2026-12-19 12:00") == date("2026-12-21 08:00"))
        #expect(quietUntil("2026-12-20 23:59") == date("2026-12-21 08:00"))
    }

    @Test func oneDayAWeek() {
        var hours = standard
        hours.availableDays = [5]
        #expect(quietUntil("2026-12-17 12:00", hours) == nil)
        #expect(quietUntil("2026-12-17 17:00", hours) == date("2026-12-24 08:00"))
    }

    @Test func nextChangeFollowsTheDay() {
        func next(_ text: String) -> Date? { standard.nextChange(after: date(text), calendar: calendar()) }
        #expect(next("2026-12-17 07:00") == date("2026-12-17 08:00"))
        #expect(next("2026-12-17 08:00") == date("2026-12-17 17:00"))
        #expect(next("2026-12-17 17:00") == date("2026-12-18 08:00"))
        #expect(next("2026-12-18 17:00") == date("2026-12-21 08:00"))
    }

    @Test func nightShiftEndsTheNextDay() {
        // Monday to Friday evenings, so the last one ends on Saturday morning.
        let hours = QuietHours(availableFrom: 22 * 60, availableTo: 6 * 60, availableDays: [2, 3, 4, 5, 6])
        #expect(hours.endsNextDay)
        #expect(quietUntil("2026-12-17 21:59", hours) == date("2026-12-17 22:00"))
        #expect(quietUntil("2026-12-17 23:00", hours) == nil)
        #expect(quietUntil("2026-12-18 05:59", hours) == nil)
        #expect(quietUntil("2026-12-18 06:00", hours) == date("2026-12-18 22:00"))
        #expect(quietUntil("2026-12-19 05:59", hours) == nil)
        #expect(quietUntil("2026-12-19 06:00", hours) == date("2026-12-21 22:00"))
        #expect(quietUntil("2026-12-21 03:00", hours) == date("2026-12-21 22:00"))
        #expect(hours.nextChange(after: date("2026-12-17 23:00"), calendar: calendar()) == date("2026-12-18 06:00"))
    }

    @Test func untilMidnight() {
        let hours = QuietHours(availableFrom: 8 * 60, availableTo: 0, availableDays: everyDay)
        #expect(quietUntil("2026-12-17 23:59", hours) == nil)
        #expect(quietUntil("2026-12-18 00:00", hours) == date("2026-12-18 08:00"))
    }

    @Test func sameTimeMeansAllDay() {
        // Only the weekend is quiet, from midnight to midnight whatever the time.
        let hours = QuietHours(availableFrom: 8 * 60, availableTo: 8 * 60, availableDays: [2, 3, 4, 5, 6])
        #expect(hours.isAllDay)
        #expect(quietUntil("2026-12-17 03:00", hours) == nil)
        #expect(quietUntil("2026-12-18 23:59", hours) == nil)
        #expect(quietUntil("2026-12-19 00:00", hours) == date("2026-12-21 00:00"))
        #expect(hours.nextChange(after: date("2026-12-17 03:00"), calendar: calendar()) == date("2026-12-19 00:00"))
    }

    @Test func neverQuiet() {
        let always = QuietHours(availableFrom: 0, availableTo: 0, availableDays: everyDay)
        #expect(quietUntil("2026-12-17 03:00", always) == nil)
        #expect(always.nextChange(after: date("2026-12-17 03:00"), calendar: calendar()) == nil)

        let noDays = QuietHours(availableFrom: 8 * 60, availableTo: 17 * 60, availableDays: [])
        #expect(quietUntil("2026-12-17 03:00", noDays) == nil)
        #expect(noDays.nextChange(after: date("2026-12-17 03:00"), calendar: calendar()) == nil)
    }

    @Test func daylightSavingKeepsTheWallClockTime() throws {
        // The clocks go forward on Sunday 28 March 2027 and back on Sunday 31 October 2027.
        let hours = QuietHours(availableFrom: 8 * 60, availableTo: 17 * 60, availableDays: everyDay)
        let spring = try #require(quietUntil("2027-03-27 17:00", hours))
        #expect(spring == date("2027-03-28 08:00"))
        #expect(spring.timeIntervalSince(date("2027-03-27 17:00")) / 3600 == 14)
        let autumn = try #require(quietUntil("2027-10-30 17:00", hours))
        #expect(autumn == date("2027-10-31 08:00"))
        #expect(autumn.timeIntervalSince(date("2027-10-30 17:00")) / 3600 == 16)
    }

    @Test func timeSkippedByDaylightSaving() {
        // 2:30 doesn't exist on 28 March 2027: it goes from 2:00 straight to 3:00.
        let from = QuietHours(availableFrom: 2 * 60 + 30, availableTo: 17 * 60, availableDays: everyDay)
        #expect(quietUntil("2027-03-28 01:59", from) == date("2027-03-28 03:00"))
        #expect(quietUntil("2027-03-28 03:00", from) == nil)

        // Nothing left of 2:10 to 2:50 that night.
        let inside = QuietHours(availableFrom: 2 * 60 + 10, availableTo: 2 * 60 + 50, availableDays: everyDay)
        #expect(quietUntil("2027-03-28 01:00", inside) == date("2027-03-29 02:10"))
    }

    @Test func timeRepeatedByDaylightSaving() {
        // 2:30 comes twice on 31 October 2027; the first one counts, and it doesn't turn
        // quiet again in between.
        let hours = QuietHours(availableFrom: 2 * 60 + 30, availableTo: 17 * 60, availableDays: everyDay)
        let first = date("2027-10-31 01:00").addingTimeInterval(90 * 60)
        #expect(quietUntil("2027-10-31 01:00", hours) == first)
        for minutes in stride(from: 0.0, through: 120, by: 10) {
            #expect(hours.quietUntil(at: first.addingTimeInterval(minutes * 60), calendar: calendar()) == nil)
        }
    }

    @Test func dayWithoutMidnight() {
        // Cairo's clocks go from 0:00 to 1:00 on Friday 24 April 2026.
        let cairo = calendar("Africa/Cairo")
        let allDay = QuietHours(availableFrom: 0, availableTo: 0, availableDays: [6])
        #expect(allDay.quietUntil(at: date("2026-04-23 23:59", cairo), calendar: cairo) == date("2026-04-24 01:00", cairo))
        #expect(allDay.nextChange(after: date("2026-04-24 12:00", cairo), calendar: cairo) == date("2026-04-25 00:00", cairo))
        let morning = QuietHours(availableFrom: 8 * 60, availableTo: 17 * 60, availableDays: everyDay)
        #expect(morning.quietUntil(at: date("2026-04-23 18:00", cairo), calendar: cairo) == date("2026-04-24 08:00", cairo))
        #expect(morning.quietUntil(at: date("2026-04-24 18:00", cairo), calendar: cairo) == date("2026-04-25 08:00", cairo))
    }

    /// Every half hour around both clock changes: a quiet period has an end that's
    /// available, and nothing changes before the announced next change.
    @Test(arguments: [
        QuietHours.standard,
        QuietHours(availableFrom: 22 * 60, availableTo: 6 * 60, availableDays: [1, 6, 7]),
        QuietHours(availableFrom: 2 * 60 + 30, availableTo: 2 * 60 + 45, availableDays: everyDay),
        QuietHours(availableFrom: 0, availableTo: 0, availableDays: [1, 2]),
    ]) func endsAndChangesAgree(hours: QuietHours) throws {
        let calendar = calendar()
        for start in ["2027-03-26 00:00", "2027-10-29 00:00"] {
            for step in 0..<(5 * 24 * 2) {
                let now = date(start).addingTimeInterval(Double(step) * 1800)
                let quietUntil = hours.quietUntil(at: now, calendar: calendar)
                let next = try #require(hours.nextChange(after: now, calendar: calendar))
                #expect(next > now)
                #expect((hours.quietUntil(at: next, calendar: calendar) == nil) == (quietUntil != nil))
                #expect((hours.quietUntil(at: next.addingTimeInterval(-1), calendar: calendar) == nil) == (quietUntil == nil))
            }
        }
    }

    @Test func rejectsInvalidStoredValues() {
        #expect(QuietHours(validFrom: 480, to: 1020, days: [2, 3, 4, 5, 6]) == .standard)
        #expect(QuietHours(validFrom: -1, to: 1020, days: [2]) == nil)
        #expect(QuietHours(validFrom: 480, to: 1440, days: [2]) == nil)
        #expect(QuietHours(validFrom: 480, to: 1020, days: []) == nil)
        #expect(QuietHours(validFrom: 480, to: 1020, days: [0, 2]) == nil)
    }
}

@Suite struct SnoozeScheduleTests {
    private let calendar = KufiCoreTests.calendar()

    private func silence(_ schedule: SnoozeSchedule, _ text: String) -> SnoozeSchedule.Silence? {
        schedule.silence(at: date(text), calendar: calendar)
    }

    @Test func snoozeWithoutQuietHours() {
        let schedule = SnoozeSchedule(snoozedUntil: date("2026-12-17 10:00"))
        #expect(silence(schedule, "2026-12-17 09:59") == .init(reason: .snooze, until: date("2026-12-17 10:00")))
        #expect(silence(schedule, "2026-12-17 10:00") == nil)
        #expect(silence(SnoozeSchedule(), "2026-12-17 03:00") == nil)
    }

    @Test func quietHoursWithoutSnooze() {
        let schedule = SnoozeSchedule(quietHours: .standard)
        #expect(silence(schedule, "2026-12-17 12:00") == nil)
        #expect(silence(schedule, "2026-12-17 18:00") == .init(reason: .quietHours, until: date("2026-12-18 08:00")))
    }

    @Test func quietHoursTakeOverFromASnooze() {
        let schedule = SnoozeSchedule(snoozedUntil: date("2026-12-17 17:20"), quietHours: .standard)
        #expect(silence(schedule, "2026-12-17 16:50")
            == .init(reason: .snooze, until: date("2026-12-17 17:20"), thenQuietUntil: date("2026-12-18 08:00")))
        #expect(silence(schedule, "2026-12-17 17:00") == .init(reason: .quietHours, until: date("2026-12-18 08:00")))
    }

    @Test func snoozeOutlastsQuietHours() {
        let schedule = SnoozeSchedule(snoozedUntil: date("2026-12-18 08:30"), quietHours: .standard)
        #expect(silence(schedule, "2026-12-18 07:50") == .init(reason: .snooze, until: date("2026-12-18 08:30")))
        #expect(silence(schedule, "2026-12-18 08:10") == .init(reason: .snooze, until: date("2026-12-18 08:30")))
        #expect(silence(schedule, "2026-12-18 08:30") == nil)
    }

    @Test func resumeSkipsOnlyTheCurrentQuietPeriod() {
        var schedule = SnoozeSchedule(snoozedUntil: date("2026-12-17 18:30"), quietHours: .standard)
        schedule.resume(at: date("2026-12-17 18:00"), calendar: calendar)
        #expect(schedule.snoozedUntil == nil)
        #expect(schedule.resumedUntil == date("2026-12-18 08:00"))
        #expect(silence(schedule, "2026-12-17 18:00") == nil)
        #expect(silence(schedule, "2026-12-18 07:59") == nil)
        #expect(schedule.isQuietPeriodSkipped(at: date("2026-12-17 18:00"), calendar: calendar))
        #expect(!schedule.isQuietPeriodSkipped(at: date("2026-12-18 08:00"), calendar: calendar))
        #expect(silence(schedule, "2026-12-18 17:00") == .init(reason: .quietHours, until: date("2026-12-21 08:00")))
    }

    @Test func resumeBeforeQuietHoursDoesntSkipThem() {
        var schedule = SnoozeSchedule(snoozedUntil: date("2026-12-17 17:20"), quietHours: .standard)
        schedule.resume(at: date("2026-12-17 16:50"), calendar: calendar)
        #expect(silence(schedule, "2026-12-17 16:50") == nil)
        #expect(silence(schedule, "2026-12-17 17:00")?.reason == .quietHours)
    }

    @Test func snoozeAfterResumeDuringQuietHours() {
        var schedule = SnoozeSchedule(quietHours: .standard)
        schedule.resume(at: date("2026-12-17 18:00"), calendar: calendar)
        schedule.snoozedUntil = date("2026-12-17 19:00")
        #expect(silence(schedule, "2026-12-17 18:00") == .init(reason: .snooze, until: date("2026-12-17 19:00")))
        #expect(silence(schedule, "2026-12-17 19:00") == nil)
    }

    @Test func nextChangeIsTheEarliest() {
        func next(_ schedule: SnoozeSchedule, _ text: String) -> Date? {
            schedule.nextChange(after: date(text), calendar: calendar)
        }
        #expect(next(SnoozeSchedule(), "2026-12-17 12:00") == nil)
        #expect(next(SnoozeSchedule(snoozedUntil: date("2026-12-17 11:00")), "2026-12-17 12:00") == nil)
        let both = SnoozeSchedule(snoozedUntil: date("2026-12-17 17:20"), quietHours: .standard)
        #expect(next(both, "2026-12-17 16:50") == date("2026-12-17 17:00"))
        #expect(next(both, "2026-12-17 17:00") == date("2026-12-17 17:20"))
        #expect(next(both, "2026-12-17 17:20") == date("2026-12-18 08:00"))
    }
}

@Suite struct PopupScreenTests {
    /// The main display, one to its right and one above.
    private let frames = [
        CGRect(x: 0, y: 0, width: 1440, height: 900),
        CGRect(x: 1440, y: -200, width: 2560, height: 1440),
        CGRect(x: 0, y: 900, width: 1440, height: 900),
    ]

    @Test func followsThePointer() {
        func index(_ x: Double, _ y: Double) -> Int? {
            PopupScreen.pointer.index(in: frames, pointer: CGPoint(x: x, y: y))
        }
        #expect(index(700, 400) == 0)
        #expect(index(1440, 400) == 1)
        #expect(index(700, 1200) == 2)
        // The menu bar at the very top still belongs to the main display.
        #expect(index(700, 900) == 0)
        #expect(index(-50, -50) == 0)
    }

    @Test func staysOnTheMainDisplay() {
        #expect(PopupScreen.main.index(in: frames, pointer: CGPoint(x: 2000, y: 400)) == 0)
    }

    @Test(arguments: PopupScreen.allCases) func withoutAScreen(choice: PopupScreen) {
        #expect(choice.index(in: [], pointer: .zero) == nil)
    }
}

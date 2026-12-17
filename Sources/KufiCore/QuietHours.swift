import Foundation

/// When you're available for coffee each week; the rest is quiet. Works in wall-clock time,
/// so daylight saving changes and travelling don't shift it.
public struct QuietHours: Equatable, Sendable {
    /// Minutes after midnight.
    public var availableFrom: Int
    /// Minutes after midnight. Before `availableFrom`, it's on the next day (a night shift);
    /// the same time means available all day.
    public var availableTo: Int
    /// `Calendar` weekdays, 1 is Sunday. A night shift counts for the day it starts on.
    /// Without any day there's no schedule to follow, so nothing is quiet.
    public var availableDays: Set<Int>

    /// Monday to Friday, 8:00 to 17:00.
    public static let standard = QuietHours(availableFrom: 8 * 60, availableTo: 17 * 60, availableDays: [2, 3, 4, 5, 6])

    public init(availableFrom: Int, availableTo: Int, availableDays: Set<Int>) {
        self.availableFrom = availableFrom
        self.availableTo = availableTo
        self.availableDays = availableDays
    }

    /// For stored values; `nil` if they make no sense.
    public init?(validFrom from: Int, to: Int, days: [Int]) {
        let minutes = 0..<(24 * 60)
        guard minutes.contains(from), minutes.contains(to),
              !days.isEmpty, days.allSatisfy((1...7).contains)
        else { return nil }
        self.init(availableFrom: from, availableTo: to, availableDays: Set(days))
    }

    public var isAllDay: Bool { availableFrom == availableTo }
    public var endsNextDay: Bool { availableTo < availableFrom }

    /// When the quiet period around `date` ends, or `nil` if it isn't quiet then.
    public func quietUntil(at date: Date, calendar: Calendar) -> Date? {
        let available = availability(around: date, calendar: calendar)
        guard !available.contains(where: { $0.start <= date && date < $0.end }) else { return nil }
        return available.first { $0.start > date }?.start
    }

    /// When it next turns quiet or available, or `nil` if it's never quiet.
    public func nextChange(after date: Date, calendar: Calendar) -> Date? {
        if let end = quietUntil(at: date, calendar: calendar) { return end }
        guard let end = availability(around: date, calendar: calendar)
            .first(where: { $0.start <= date && date < $0.end })?.end,
            // Still available after that: all week, all day.
            quietUntil(at: end, calendar: calendar) != nil
        else { return nil }
        return end
    }

    /// The available times from yesterday (which may end today) to two weeks ahead, in
    /// order, with the ones that touch joined.
    private func availability(around date: Date, calendar: Calendar) -> [DateInterval] {
        var result: [DateInterval] = []
        let today = calendar.startOfDay(for: date)
        for offset in -1...14 {
            guard let interval = availability(on: offset, from: today, calendar: calendar) else { continue }
            if let last = result.last, interval.start <= last.end {
                result[result.count - 1] = DateInterval(start: last.start, end: max(last.end, interval.end))
            } else {
                result.append(interval)
            }
        }
        return result
    }

    private func availability(on offset: Int, from today: Date, calendar: Calendar) -> DateInterval? {
        func day(_ offset: Int) -> Date? {
            calendar.date(byAdding: .day, value: offset, to: today).map(calendar.startOfDay)
        }
        /// A time skipped by daylight saving becomes the first one after the gap.
        func time(_ minutes: Int, on day: Date) -> Date? {
            calendar.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: day)
        }

        guard let day1 = day(offset), let day2 = day(offset + 1),
              availableDays.contains(calendar.component(.weekday, from: day1))
        else { return nil }
        if isAllDay { return DateInterval(start: day1, end: day2) }
        guard let start = time(availableFrom, on: day1),
              let end = time(availableTo, on: endsNextDay ? day2 : day1),
              // Both can be skipped by daylight saving.
              start < end
        else { return nil }
        return DateInterval(start: start, end: end)
    }
}

/// Everything that decides whether coffee requests are declined: snoozing by hand, quiet
/// hours, and resuming during quiet hours.
public struct SnoozeSchedule: Equatable, Sendable {
    /// Snoozed by hand.
    public var snoozedUntil: Date?
    /// `nil` if turned off.
    public var quietHours: QuietHours?
    /// After "Resume" during quiet hours: the end of that quiet period. They apply again after it.
    public var resumedUntil: Date?

    public init(snoozedUntil: Date? = nil, quietHours: QuietHours? = nil, resumedUntil: Date? = nil) {
        self.snoozedUntil = snoozedUntil
        self.quietHours = quietHours
        self.resumedUntil = resumedUntil
    }

    /// Why Kufi is quiet and for how long.
    public struct Silence: Equatable, Sendable {
        public enum Reason: Equatable, Sendable {
            case snooze
            case quietHours
        }

        public let reason: Reason
        public let until: Date
        /// Set if quiet hours take over when the snooze ends: when those end.
        public let thenQuietUntil: Date?

        public init(reason: Reason, until: Date, thenQuietUntil: Date? = nil) {
            self.reason = reason
            self.until = until
            self.thenQuietUntil = thenQuietUntil
        }
    }

    /// `nil` while requests come through. With a snooze during quiet hours, the one that
    /// lasts longer counts.
    public func silence(at now: Date, calendar: Calendar) -> Silence? {
        let quietEnd = quietUntil(at: now, calendar: calendar)
        if let snoozedUntil, snoozedUntil > now, snoozedUntil > quietEnd ?? now {
            return Silence(reason: .snooze, until: snoozedUntil,
                           thenQuietUntil: quietUntil(at: snoozedUntil, calendar: calendar))
        }
        return quietEnd.map { Silence(reason: .quietHours, until: $0) }
    }

    /// It would be quiet now, but you resumed.
    public func isQuietPeriodSkipped(at now: Date, calendar: Calendar) -> Bool {
        guard let resumedUntil, resumedUntil > now else { return false }
        return quietHours?.quietUntil(at: now, calendar: calendar) != nil
    }

    /// When to look again, as something may be different then.
    public func nextChange(after now: Date, calendar: Calendar) -> Date? {
        [snoozedUntil, resumedUntil, quietHours?.nextChange(after: now, calendar: calendar)]
            .compactMap { $0 }
            .filter { $0 > now }
            .min()
    }

    /// Lets requests through again: ends the snooze and skips the rest of the current quiet
    /// period, but not the next one.
    public mutating func resume(at now: Date, calendar: Calendar) {
        snoozedUntil = nil
        resumedUntil = quietHours?.quietUntil(at: now, calendar: calendar)
    }

    private func quietUntil(at date: Date, calendar: Calendar) -> Date? {
        if let resumedUntil, date < resumedUntil { return nil }
        return quietHours?.quietUntil(at: date, calendar: calendar)
    }
}

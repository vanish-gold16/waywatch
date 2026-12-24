//
//  Journal.swift
//  waywatch
//
//  Counts what the Stats screen shows. Knows nothing about the database or the screen,
//  so the numbers can be checked on their own
//
import Foundation

struct Journal {

    struct Entry {
        /// nil when nobody remembers; such an entry counts only in the whole time
        let date: Date?
        let seconds: Int
        let units: Int
        let type: MediaType
        /// `Media.id` of the work
        let workId: String
        /// The day is only likely, see `Work`. Good for a sum, but not for a streak
        var isGuess = false
        /// Another round: it adds to the first one instead of taking its place
        var isRepeat = false
    }

    enum Period: String, CaseIterable, Identifiable {
        case week = "Week"
        case month = "Month"
        case year = "Year"
        case all = "All"

        var id: Self { self }

        /// What one bar of the chart stands for
        var step: Calendar.Component { self == .week || self == .month ? .day : .month }
    }

    /// One bar: a day or a month
    struct Bar: Identifiable {
        let start: Date
        var seconds: [MediaType: Int] = [:]

        var id: Date { start }
        var total: Int { seconds.values.reduce(0, +) }
    }

    let entries: [Entry]
    var calendar = Calendar.current
    var now = Date.now

    // MARK: - Periods

    /// The week is the last 7 days and the year is the last 12 months, both with the current
    /// one, so that Monday and January don't start with an empty chart. nil means no beginning
    func interval(of period: Period) -> DateInterval? {
        let days: (Int) -> DateInterval = { count in
            let today = calendar.startOfDay(for: now)
            return interval(from: calendar.date(byAdding: .day, value: 1 - count, to: today)!, adding: .day, count)
        }
        switch period {
        case .week: return days(7)
        case .month: return days(30)
        case .year:
            let month = calendar.dateInterval(of: .month, for: now)!.start
            return interval(from: calendar.date(byAdding: .month, value: -11, to: month)!, adding: .month, 12)
        case .all: return nil
        }
    }

    /// The same length of time right before the period, to compare with
    func intervalBefore(_ period: Period) -> DateInterval? {
        guard let current = interval(of: period) else { return nil }
        let start = switch period {
        case .week: calendar.date(byAdding: .day, value: -7, to: current.start)!
        case .month: calendar.date(byAdding: .day, value: -30, to: current.start)!
        case .year, .all: calendar.date(byAdding: .month, value: -12, to: current.start)!
        }
        return DateInterval(start: start, end: current.start)
    }

    func entries(in interval: DateInterval?) -> [Entry] {
        guard let interval else { return entries }
        // `DateInterval.contains` counts the end too, and midnight would belong to two days
        return entries.filter { entry in
            entry.date.map { $0 >= interval.start && $0 < interval.end } ?? false
        }
    }

    // MARK: - Numbers

    func seconds(in interval: DateInterval?) -> Int {
        entries(in: interval).reduce(0) { $0 + $1.seconds }
    }

    /// nil when there is nothing before the period to compare with
    func change(for period: Period) -> Int? {
        guard let before = intervalBefore(period) else { return nil }
        let past = seconds(in: before)
        return past == 0 ? nil : seconds(in: interval(of: period)) - past
    }

    /// Every day or month of the period, the empty ones too
    func bars(for period: Period) -> [Bar] {
        let visible = entries(in: interval(of: period))
        let first = interval(of: period)?.start ?? visible.compactMap(\.date).min()
        guard let first else { return [] }

        let end = interval(of: period)?.end ?? now
        var bars: [Bar] = []
        var start = calendar.dateInterval(of: period.step, for: first)!.start
        while start < end {
            bars.append(Bar(start: start))
            start = calendar.date(byAdding: period.step, value: 1, to: start)!
        }
        let places = Dictionary(uniqueKeysWithValues: bars.enumerated().map { ($1.start, $0) })
        for entry in visible {
            guard let date = entry.date,
                  let place = places[calendar.dateInterval(of: period.step, for: date)!.start] else { continue }
            bars[place].seconds[entry.type, default: 0] += entry.seconds
        }
        return bars
    }

    /// Types with something in them, the longest first
    func types(in interval: DateInterval?) -> [(type: MediaType, seconds: Int, units: Int)] {
        Dictionary(grouping: entries(in: interval), by: \.type)
            .map { type, entries in
                (type, entries.reduce(0) { $0 + $1.seconds }, entries.reduce(0) { $0 + $1.units })
            }
            .sorted { $0.1 > $1.1 }
    }

    /// The longest first
    func works(in interval: DateInterval?) -> [(workId: String, seconds: Int)] {
        Dictionary(grouping: entries(in: interval), by: \.workId)
            .map { workId, entries in (workId, entries.reduce(0) { $0 + $1.seconds }) }
            // ties would otherwise change places every time the screen is drawn
            .sorted { $0.1 != $1.1 ? $0.1 > $1.1 : $0.0 < $1.0 }
    }

    // MARK: - Days in a row

    /// Today without entries doesn't break the streak yet: the day isn't over
    var streak: (current: Int, longest: Int) {
        let days = days(of: entries)
        let dayBefore = { (day: Date) in calendar.date(byAdding: .day, value: -1, to: day)! }
        func length(endingAt day: Date) -> Int {
            var day = day, length = 0
            while days.contains(day) { length += 1; day = dayBefore(day) }
            return length
        }
        let today = calendar.startOfDay(for: now)
        let current = length(endingAt: days.contains(today) ? today : dayBefore(today))
        let lastDays = days.filter { !days.contains(calendar.date(byAdding: .day, value: 1, to: $0)!) }
        return (current, lastDays.map(length).max() ?? 0)
    }

    func activeDays(in interval: DateInterval?) -> Int {
        days(of: entries(in: interval)).count
    }

    private func days(of entries: [Entry]) -> Set<Date> {
        Set(entries.compactMap { entry in entry.isGuess ? nil : entry.date.map(calendar.startOfDay) })
    }

    private func interval(from start: Date, adding component: Calendar.Component, _ count: Int) -> DateInterval {
        DateInterval(start: start, end: calendar.date(byAdding: component, value: count, to: start)!)
    }
}

// MARK: - Watched, but not logged

extension Journal {

    /// A work as the library knows it. Marking it as watched is enough for the statistics:
    /// whatever the sessions don't cover is counted from its length and dates
    struct Work {
        let id: String
        let type: MediaType
        /// Episodes or chapters behind the user; nil for a finished work taken as a whole
        let units: Int?
        /// Length of an episode or of the whole work; 0 when it is unknown
        let unitSeconds: Int
        var startedAt: Date? = nil
        var finishedAt: Date? = nil
        var sessions: [Entry] = []

        /// What is missing from the journal
        func unlogged(calendar: Calendar = .current) -> [Entry] {
            let logged = sessions.filter { !$0.isRepeat }
            let count = units ?? 1
            let missing = units.map { max(0, $0 - logged.reduce(0) { $0 + $1.units }) } ?? 1
            // an evening can be logged without the number of episodes, so the time is compared too
            let rest = max(0, count * unitSeconds - logged.reduce(0) { $0 + $1.seconds })
            let seconds = min(missing * unitSeconds, rest)
            guard missing > 0, seconds > 0 || (units != nil && unitSeconds == 0) else { return [] }

            guard let finishedAt, units != nil, let startedAt, startedAt < finishedAt else {
                return [Entry(date: finishedAt, seconds: seconds, units: units == nil ? 0 : missing, type: type, workId: id)]
            }
            return spread(missing, seconds: seconds, from: startedAt, to: finishedAt, calendar: calendar)
        }

        /// Nobody watches a season in one day, so the episodes go evenly over the days between
        /// the two dates, and the last one falls on the day of finishing
        private func spread(_ count: Int, seconds: Int, from start: Date, to end: Date, calendar: Calendar) -> [Entry] {
            let first = calendar.startOfDay(for: start)
            let days = calendar.dateComponents([.day], from: first, to: calendar.startOfDay(for: end)).day! + 1
            let byDay = Dictionary(grouping: 0..<count) { (($0 + 1) * days + count - 1) / count - 1 }
            return byDay.keys.sorted().map { day in
                let units = byDay[day]!
                // differences of a running total: rounded parts still make the exact sum
                let part = seconds * (units.last! + 1) / count - seconds * units.first! / count
                let isLast = day == days - 1
                return Entry(date: isLast ? end : calendar.date(byAdding: .day, value: day, to: first)!,
                             seconds: part, units: units.count, type: type, workId: id, isGuess: !isLast)
            }
        }
    }
}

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
        let date: Date
        let seconds: Int
        let units: Int
        let type: MediaType
        /// `Media.id` of the work
        let workId: String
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
        return entries.filter { $0.date >= interval.start && $0.date < interval.end }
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
        let first = interval(of: period)?.start ?? visible.map(\.date).min()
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
            guard let place = places[calendar.dateInterval(of: period.step, for: entry.date)!.start] else { continue }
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
        let days = Set(entries.map { calendar.startOfDay(for: $0.date) })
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
        Set(entries(in: interval).map { calendar.startOfDay(for: $0.date) }).count
    }

    private func interval(from start: Date, adding component: Calendar.Component, _ count: Int) -> DateInterval {
        DateInterval(start: start, end: calendar.date(byAdding: component, value: count, to: start)!)
    }
}

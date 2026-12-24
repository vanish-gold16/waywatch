//
//  TimeChart.swift
//  waywatch
//
//  The total of a period and a bar for each of its days or months.
//  A tap on a bar shows what it is made of, a second one goes back to the total
//
import Charts
import SwiftUI

struct TimeChart: View {

    let journal: Journal
    let period: Journal.Period

    /// start of the chosen bar
    @State private var chosen: Date?

    private static let height: CGFloat = 200

    var body: some View {
        let bars = journal.bars(for: period)
        let selected = bars.first { $0.start == chosen }

        VStack(alignment: .leading, spacing: Waywatch.Space.x4) {
            headline(selected: selected)
            chart(bars, selected: selected)
        }
        .padding(.vertical, Waywatch.Space.x2)
        .onChange(of: period) { chosen = nil }
        .sensoryFeedback(.selection, trigger: selected?.start)
    }

    // MARK: - Headline

    private func headline(selected: Journal.Bar?) -> some View {
        VStack(alignment: .leading, spacing: Waywatch.Space.x1) {
            Text(selected.map { title(of: $0) } ?? "Time Spent")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Text((selected?.total ?? journal.seconds(in: journal.interval(of: period))).timeSpent)
                .font(.system(.largeTitle, design: .rounded, weight: .bold))
            // always one line high, so that the chart doesn't jump at a tap
            Text(selected.map(parts) ?? comparison ?? " ")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .accessibilityElement(children: .combine)
    }

    private func title(of bar: Journal.Bar) -> String {
        let format: Date.FormatStyle = period.step == .day ? .dateTime.weekday(.wide).day().month() : .dateTime.month(.wide).year()
        return bar.start.formatted(format.locale(.interface))
    }

    /// "Anime 1h 12m · Manga 20m"
    private func parts(of bar: Journal.Bar) -> String {
        guard bar.total > 0 else { return "Nothing logged" }
        return MediaType.allCases
            .compactMap { type in bar.seconds[type].map { "\(type.pluralTitle) \($0.timeSpent)" } }
            .joined(separator: " · ")
    }

    private var comparison: String? {
        guard let change = journal.change(for: period) else { return nil }
        let before = switch period {
        case .week: "the 7 days before"
        case .month: "the 30 days before"
        case .year, .all: "the year before"
        }
        if abs(change) < 60 { return "Same as \(before)" }
        return "\(abs(change).timeSpent) \(change > 0 ? "more" : "less") than \(before)"
    }

    // MARK: - Chart

    private func chart(_ bars: [Journal.Bar], selected: Journal.Bar?) -> some View {
        let longest = bars.map(\.total).max() ?? 0
        // short bars would all be "0h"
        let secondsInUnit = longest >= 2 * 3600 ? 3600.0 : 60.0
        let suffix = longest >= 2 * 3600 ? "h" : "m"

        return Chart(bars) { bar in
            ForEach(segments(of: bar, longest: longest)) { segment in
                BarMark(
                    x: .value("Date", bar.start, unit: period.step),
                    yStart: .value("From", segment.from / secondsInUnit),
                    yEnd: .value("To", segment.to / secondsInUnit),
                    width: .ratio(0.7)
                )
                .cornerRadius(2)
                .foregroundStyle(Waywatch.Palette.chart(segment.type))
                .opacity(selected == nil || selected?.start == bar.start ? 1 : 0.35)
                .accessibilityLabel("\(title(of: bar)), \(segment.type.pluralTitle)")
                .accessibilityValue((bar.seconds[segment.type] ?? 0).timeSpent)
            }
        }
        .chartGesture { proxy in
            SpatialTapGesture().onEnded { tap in
                guard let date: Date = proxy.value(atX: tap.location.x) else { return }
                // the whole column answers, not only the colored part
                let start = bars.last { $0.start <= date }?.start
                withAnimation(.snappy) { chosen = start == chosen ? nil : start }
            }
        }
        .chartXScale(domain: (bars.first?.start ?? .now)...end(of: bars))
        .chartYScale(domain: 0...max(Double(longest) / secondsInUnit, 1))
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: period == .week ? 7 : 5)) { _ in
                AxisValueLabel(format: axisFormat, centered: period != .month)
            }
        }
        .chartYAxis {
            AxisMarks(values: .automatic(desiredCount: 4)) { value in
                AxisGridLine()
                AxisValueLabel {
                    if let number = value.as(Double.self) { Text("\(number, format: .number.locale(.interface))\(suffix)") }
                }
            }
        }
        .frame(height: Self.height)
    }

    private var axisFormat: Date.FormatStyle {
        switch period {
        case .week: .dateTime.weekday(.abbreviated).locale(.interface)
        case .month: .dateTime.day().month(.abbreviated).locale(.interface)
        case .year, .all: .dateTime.month(.abbreviated).locale(.interface)
        }
    }

    private func end(of bars: [Journal.Bar]) -> Date {
        let calendar = Calendar.current
        return bars.last.flatMap { calendar.date(byAdding: period.step, value: 1, to: $0.start) } ?? .now
    }

    private struct Segment: Identifiable {
        let type: MediaType
        let from: Double
        let to: Double
        var id: MediaType { type }
    }

    /// Types always go in the same order, with a thin gap that keeps neighbours apart
    /// for those who can't tell their colors
    private func segments(of bar: Journal.Bar, longest: Int) -> [Segment] {
        let gap = Double(longest) * 2 / Self.height
        var bottom = 0.0
        return MediaType.allCases.compactMap { type in
            guard let seconds = bar.seconds[type], seconds > 0 else { return nil }
            let top = bottom + Double(seconds)
            defer { bottom = top }
            return Segment(type: type, from: bottom == 0 ? 0 : min(bottom + gap, top), to: top)
        }
    }
}

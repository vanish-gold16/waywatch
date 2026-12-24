//
//  DiaryView.swift
//  waywatch
//
//  What was finished and when, month by month
//
import SwiftData
import SwiftUI

struct DiaryView: View {

    @Query private var items: [LibraryItem]

    var body: some View {
        let finished = items.filter { $0.status == .completed }
        let undated = finished.filter { $0.finishedAt == nil }

        List {
            ForEach(Self.months(of: finished), id: \.start) { month in
                Section(month.start.formatted(.dateTime.month(.wide).year().locale(.interface))) {
                    ForEach(month.items) { item in
                        NavigationLink(value: item.media) {
                            HStack(spacing: Waywatch.Space.x3) {
                                VStack {
                                    Text(item.finishedAt ?? .now, format: .dateTime.day())
                                        .font(.system(.title3, design: .rounded, weight: .bold))
                                    Text(item.finishedAt ?? .now, format: .dateTime.weekday())
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                .frame(width: 36)
                                MediaRow(media: item.media)
                                Spacer(minLength: 0)
                                if let score = item.score {
                                    Text(score, format: .score)
                                        .font(.system(.title2, design: .rounded, weight: .bold))
                                }
                            }
                        }
                    }
                }
            }
            if !undated.isEmpty {
                NavigationLink {
                    UndatedView()
                } label: {
                    LabeledContent("Without a Date", value: undated.count, format: .number)
                }
            }
        }
        .listStyle(.plain)
        .monospacedDigit()
        .overlay {
            if finished.isEmpty {
                ContentUnavailableView("Nothing finished yet", systemImage: "checkmark.circle",
                                       description: Text("Works marked as completed show up here by date."))
            }
        }
        .navigationTitle("Finished")
    }

    private static func months(of items: [LibraryItem]) -> [(start: Date, items: [LibraryItem])] {
        let dated = items.compactMap { item in item.finishedAt.map { (date: $0, item: item) } }
        return Dictionary(grouping: dated) { Calendar.current.dateInterval(of: .month, for: $0.date)!.start }
            .map { start, entries in (start, entries.sorted { $0.date > $1.date }.map(\.item)) }
            .sorted { $0.0 > $1.0 }
    }
}

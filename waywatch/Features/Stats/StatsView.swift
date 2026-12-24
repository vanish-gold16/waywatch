//
//  StatsView.swift
//  waywatch
//
//  Where the time went. The numbers are counted in `Journal`
//
import SwiftData
import SwiftUI

struct StatsView: View {

    @Environment(\.modelContext) private var modelContext
    @Query private var items: [LibraryItem]

    @State private var period: Journal.Period = .week

    var body: some View {
        NavigationStack {
            let journal = Journal(items: items)
            let interval = journal.interval(of: period)

            List {
                Section {
                    TimeChart(journal: journal, period: period)
                }
                let types = journal.types(in: interval)
                if !types.isEmpty {
                    // also the legend of the chart
                    Section("By Type") {
                        ForEach(types, id: \.type) { typeRow($0.type, seconds: $0.seconds, units: $0.units) }
                    }
                }
                Section("Habits") {
                    LabeledContent("Current Streak", value: Self.days(journal.streak.current))
                    LabeledContent("Longest Streak", value: Self.days(journal.streak.longest))
                    LabeledContent("Active Days", value: journal.activeDays(in: interval), format: .number)
                    LabeledContent("Works Finished", value: finishedCount(in: interval), format: .number)
                }
                let undated = items.filter { $0.status == .completed && $0.finishedAt == nil }
                if !undated.isEmpty {
                    Section {
                        NavigationLink {
                            UndatedView()
                        } label: {
                            LabeledContent("Finished Without a Date", value: undated.count, format: .number)
                        }
                    } footer: {
                        Text("They count only under All.")
                    }
                }
                let works = topWorks(of: journal, in: interval)
                if !works.isEmpty {
                    Section("Most Time") {
                        ForEach(works, id: \.item) { item, seconds in
                            NavigationLink(value: item.media) {
                                HStack {
                                    MediaRow(media: item.media)
                                    Spacer()
                                    Text(seconds.timeSpent)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
            }
            .monospacedDigit()
            .overlay {
                if journal.entries.isEmpty { emptyState }
            }
            .onChange(of: items.count { $0.needsLength }, initial: true) { LengthLoader.fill(modelContext) }
            .navigationTitle("Stats")
            .navigationDestination(for: Media.self) { MediaDetailView(media: $0) }
            .safeAreaBar(edge: .top) {
                Picker("Period", selection: $period) {
                    ForEach(Journal.Period.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, Waywatch.Space.x4)
                .padding(.vertical, Waywatch.Space.x2)
            }
        }
    }

    private var emptyState: some View {
        ContentUnavailableView(
            "Nothing to count yet", systemImage: "chart.bar.xaxis",
            description: Text("Mark something as completed, or log an episode, a chapter or an evening.")
        )
        .background(Color(.systemGroupedBackground))
    }

    private func typeRow(_ type: MediaType, seconds: Int, units: Int) -> some View {
        LabeledContent {
            // chapters marked as read have no length
            if seconds > 0 { Text(seconds.timeSpent) }
        } label: {
            HStack(spacing: Waywatch.Space.x3) {
                Circle()
                    .fill(Waywatch.Palette.chart(type))
                    .frame(width: 10, height: 10)
                VStack(alignment: .leading) {
                    Text(type.pluralTitle)
                    if let unit = type.unit, units > 0 {
                        Text(units == 1 ? "1 \(unit)" : "\(units) \(unit)s")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    // MARK: - Data

    private static let topCount = 5

    private func topWorks(of journal: Journal, in interval: DateInterval?) -> [(item: LibraryItem, seconds: Int)] {
        let saved = items.byMediaId
        return journal.works(in: interval).filter { $0.seconds > 0 }.prefix(Self.topCount).compactMap { work in
            saved[work.workId].map { ($0, work.seconds) }
        }
    }

    private func finishedCount(in interval: DateInterval?) -> Int {
        items.count { item in
            guard item.status == .completed else { return false }
            guard let interval else { return true }
            guard let finishedAt = item.finishedAt else { return false }
            return finishedAt >= interval.start && finishedAt < interval.end
        }
    }

    private static func days(_ count: Int) -> String { count == 1 ? "1 day" : "\(count) days" }
}

#Preview {
    StatsView()
        .modelContainer(for: LibraryItem.self, inMemory: true)
}

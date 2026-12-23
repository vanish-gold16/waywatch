//
//  StatsView.swift
//  waywatch
//
//  Where the time went. The numbers are counted in `Journal`
//
import SwiftData
import SwiftUI

struct StatsView: View {

    @Query private var sessions: [Session]
    @Query private var items: [LibraryItem]

    @State private var period: Journal.Period = .week

    var body: some View {
        NavigationStack {
            let journal = Journal(entries: sessions.compactMap(\.entry))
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
                if sessions.isEmpty { emptyState }
            }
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
            "No time logged yet", systemImage: "chart.bar.xaxis",
            description: Text("Open something from your library and log an episode, a chapter or an evening.")
        )
        .background(Color(.systemGroupedBackground))
    }

    private func typeRow(_ type: MediaType, seconds: Int, units: Int) -> some View {
        LabeledContent {
            Text(seconds.timeSpent)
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
        return journal.works(in: interval).prefix(Self.topCount).compactMap { work in
            saved[work.workId].map { ($0, work.seconds) }
        }
    }

    private func finishedCount(in interval: DateInterval?) -> Int {
        items.count { item in
            guard let finishedAt = item.finishedAt else { return false }
            guard let interval else { return true }
            return finishedAt >= interval.start && finishedAt < interval.end
        }
    }

    private static func days(_ count: Int) -> String { count == 1 ? "1 day" : "\(count) days" }
}

private extension Session {
    var entry: Journal.Entry? {
        item.map { Journal.Entry(date: date, seconds: seconds, units: units, type: $0.type, workId: $0.media.id) }
    }
}

#Preview {
    StatsView()
        .modelContainer(for: LibraryItem.self, inMemory: true)
}

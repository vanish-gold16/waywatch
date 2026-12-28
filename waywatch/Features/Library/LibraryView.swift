//
//  LibraryView.swift
//  waywatch
//
//  Everything the user has: how the time goes, what is best and what is where.
//  Every widget is a short version of a screen and opens it
//
import Charts
import SwiftData
import SwiftUI

/// Screens behind the widgets
enum LibraryDestination: Hashable {
    case stats
    case ranking
    case diary
    case downloads
    case pairs
    case status(LibraryStatus)
}

struct LibraryView: View {

    @Environment(\.modelContext) private var modelContext
    @Query(sort: \LibraryItem.addedAt, order: .reverse) private var items: [LibraryItem]

    /// Bytes on the phone
    @State private var downloaded = 0
    @State private var path = NavigationPath()

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: Waywatch.Space.x6) {
                    pairs
                        .padding(.horizontal, Waywatch.Space.x4)
                    widgets
                        .padding(.horizontal, Waywatch.Space.x4)
                    BestShelf(items: items)
                    statuses
                        .padding(.horizontal, Waywatch.Space.x4)
                    downloads
                        .padding(.horizontal, Waywatch.Space.x4)
                }
                .padding(.vertical, Waywatch.Space.x2)
            }
            .background(Color(.systemGroupedBackground))
            .overlay {
                if items.isEmpty { emptyState }
            }
            .navigationTitle("Library")
            .addsFiles(to: $path)
            // a new book can take the place of the work that is open, and must not get its open sheets
            .navigationDestination(for: Media.self) { MediaDetailView(media: $0).id($0.id) }
            .opensPeople()
            .navigationDestination(for: LibraryDestination.self) { destination in
                switch destination {
                case .stats: StatsView()
                case .ranking: RankedView()
                case .diary: DiaryView()
                case .downloads: DownloadsView()
                case .pairs: PairsView()
                case .status(let status): StatusListView(status: status)
                }
            }
            .onChange(of: items.count { $0.needsLength }, initial: true) { LengthLoader.fill(modelContext) }
        }
    }

    private var emptyState: some View {
        ContentUnavailableView(
            "Your library is empty", systemImage: "books.vertical",
            description: Text("Find something in Search or on Home and add it, or bring a movie or a book of your own.")
        )
        .background(Color(.systemGroupedBackground))
    }

    // MARK: - Widgets

    private var widgets: some View {
        let journal = Journal(items: items)
        let year = Calendar.current.component(.year, from: .now)
        let finished = items.count { item in
            item.finishedAt.map { Calendar.current.component(.year, from: $0) == year } ?? false
        }
        return VStack(spacing: Waywatch.Space.x3) {
            NavigationLink(value: LibraryDestination.stats) { WeekWidget(journal: journal) }
            HStack(spacing: Waywatch.Space.x3) {
                NavigationLink(value: LibraryDestination.diary) {
                    NumberWidget(title: "Finished", icon: "checkmark.circle.fill",
                                 color: Waywatch.Palette.statusCompleted, number: finished, unit: "in \(year)")
                }
                NavigationLink(value: LibraryDestination.stats) {
                    let streak = journal.streak.current
                    NumberWidget(title: "Streak", icon: "flame.fill", color: .orange, number: streak, unit: streak == 1 ? "day" : "days")
                }
            }
        }
        .buttonStyle(.plain)
    }

    /// Only while there is something to merge
    @ViewBuilder
    private var pairs: some View {
        let pairs = items.pairs
        if let pair = pairs.first {
            NavigationLink(value: LibraryDestination.pairs) {
                row(pairs.count == 1 ? "\(pair.staying.name) is here twice" : "\(pairs.count) works are here twice",
                    icon: "arrow.triangle.merge", color: .accentColor, value: "")
            }
            .buttonStyle(.plain)
            .widgetBackground()
        }
    }

    private var statuses: some View {
        VStack(spacing: 0) {
            ForEach(LibraryStatus.choices, id: \.self) { status in
                NavigationLink(value: LibraryDestination.status(status)) {
                    row(status.listTitle, icon: status.icon, color: status.color,
                        value: items.count { $0.status == status }.formatted(.number.locale(.interface)))
                }
                if status != LibraryStatus.choices.last { Divider().padding(.leading, 56) }
            }
        }
        .buttonStyle(.plain)
        .widgetBackground()
    }

    private var downloads: some View {
        NavigationLink(value: LibraryDestination.downloads) {
            row("Downloads", icon: "arrow.down.circle.fill", color: .accentColor,
                value: waiting > 0 ? "\(waiting) on the way" : downloaded > 0 ? downloaded.fileSize : "None")
        }
        .buttonStyle(.plain)
        .widgetBackground()
        .task(id: [waiting, BookStore.shared.version, VideoStore.shared.version]) {
            downloaded = await DiskSpace.size(of: items.flatMap(\.files))
        }
    }

    private var waiting: Int {
        EpisodeDownloads.shared.queue.jobs.count + ChapterDownloads.shared.queue.jobs.count + VideoImports.shared.queue.jobs.count
    }

    private func row(_ title: String, icon: String, color: Color, value: String) -> some View {
        HStack(spacing: Waywatch.Space.x3) {
            Image(systemName: icon)
                .foregroundStyle(color)
                .frame(width: 28)
            Text(title)
            Spacer()
            Text(value)
                .foregroundStyle(.secondary)
                .monospacedDigit()
            Image(systemName: "chevron.right")
                .font(.footnote.bold())
                .foregroundStyle(.tertiary)
        }
        .padding(Waywatch.Space.x4)
        .contentShape(.rect)
    }
}

// MARK: - Pieces

extension View {
    /// The look of a system list section, for things that are not a list
    func widgetBackground() -> some View {
        background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: Waywatch.Radius.lg))
    }
}

/// The last seven days
private struct WeekWidget: View {

    let journal: Journal

    var body: some View {
        let bars = journal.bars(for: .week)
        VStack(alignment: .leading, spacing: Waywatch.Space.x3) {
            WidgetTitle(title: "Last 7 Days", icon: "chart.bar.fill", color: .accentColor)
            HStack(alignment: .bottom, spacing: Waywatch.Space.x4) {
                Text(journal.seconds(in: journal.interval(of: .week)).timeSpent)
                    .font(.system(.title, design: .rounded, weight: .bold))
                    .monospacedDigit()
                    .fixedSize()
                Chart(bars) { bar in
                    // a thin line keeps the place of a day without anything
                    BarMark(x: .value("Day", bar.start, unit: .day), y: .value("Time", max(bars.map(\.total).max() ?? 0, 1) / 40))
                        .foregroundStyle(Color(.quaternarySystemFill))
                    ForEach(MediaType.allCases) { type in
                        BarMark(x: .value("Day", bar.start, unit: .day), y: .value("Time", bar.seconds[type] ?? 0))
                            .foregroundStyle(Waywatch.Palette.chart(type))
                    }
                }
                .chartXAxis(.hidden)
                .chartYAxis(.hidden)
                .frame(height: 64)
                .accessibilityHidden(true)
            }
        }
        .padding(Waywatch.Space.x4)
        .widgetBackground()
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

private struct NumberWidget: View {

    let title: String
    let icon: String
    let color: Color
    let number: Int
    let unit: String

    var body: some View {
        VStack(alignment: .leading, spacing: Waywatch.Space.x3) {
            WidgetTitle(title: title, icon: icon, color: color)
            HStack(alignment: .firstTextBaseline, spacing: Waywatch.Space.x1) {
                Text(number, format: .number)
                    .font(.system(.title, design: .rounded, weight: .bold))
                    .monospacedDigit()
                Text(unit)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Waywatch.Space.x4)
        .widgetBackground()
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

private struct WidgetTitle: View {

    let title: String
    let icon: String
    let color: Color

    var body: some View {
        HStack(spacing: Waywatch.Space.x2) {
            Image(systemName: icon)
                .foregroundStyle(color)
                // symbols differ in height, and cards side by side must not
                .frame(height: 20)
            Text(title)
                .lineLimit(1)
            Spacer(minLength: 0)
            Image(systemName: "chevron.right")
                .font(.footnote.bold())
                .foregroundStyle(.tertiary)
        }
        .font(.subheadline.weight(.semibold))
    }
}

/// The first places of the ranking
private struct BestShelf: View {

    let items: [LibraryItem]

    private static let count = 10
    private static let coverHeight: CGFloat = 165

    var body: some View {
        let best = Ranking(items).entries.prefix(Self.count)
        VStack(alignment: .leading, spacing: Waywatch.Space.x2) {
            NavigationLink(value: LibraryDestination.ranking) {
                HStack(spacing: Waywatch.Space.x1) {
                    Text("Ranked")
                        .font(.title2.bold())
                    Image(systemName: "chevron.right")
                        .font(.headline)
                        .foregroundStyle(.secondary)
                }
            }
            .buttonStyle(.plain)
            .padding(.horizontal, Waywatch.Space.x4)

            if best.isEmpty {
                Text("Rate something, and the best of it shows up here.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, Waywatch.Space.x4)
            } else {
                ScrollView(.horizontal) {
                    LazyHStack(alignment: .top, spacing: Waywatch.Space.x3) {
                        ForEach(best) { entry in
                            NavigationLink(value: entry.item.media) { cover(for: entry.item, place: entry.place) }
                                .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, Waywatch.Space.x4)
                }
                .scrollIndicators(.hidden)
            }
        }
    }

    private func cover(for item: LibraryItem, place: Int) -> some View {
        VStack(alignment: .leading, spacing: Waywatch.Space.x1) {
            PosterView(media: item.media, height: Self.coverHeight, cornerRadius: Waywatch.Radius.md)
            HStack(alignment: .firstTextBaseline, spacing: Waywatch.Space.x1) {
                Text("\(place).")
                    .foregroundStyle(.secondary)
                Text(item.name)
                    .lineLimit(1)
                Spacer(minLength: 0)
                if let score = item.score {
                    Text(score, format: .score)
                        .font(.system(.subheadline, design: .rounded, weight: .bold))
                }
            }
            .font(.subheadline)
            .monospacedDigit()
        }
        .frame(width: Self.coverHeight * item.type.posterAspect)
        .accessibilityElement(children: .combine)
    }
}

#Preview {
    LibraryView()
        .modelContainer(for: LibraryItem.self, inMemory: true)
}

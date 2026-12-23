//
//  RankedView.swift
//  waywatch
//
//  Everything the user has touched, best first. Plans are not here, they are on Home
//
import SwiftData
import SwiftUI

struct RankedView: View {

    @Environment(\.modelContext) private var modelContext
    @Query(sort: \LibraryItem.addedAt, order: .reverse) private var items: [LibraryItem]

    @State private var filter: MediaType?
    @State private var rating: LibraryItem?
    @State private var removing: LibraryItem?

    var body: some View {
        NavigationStack {
            let touched = items.filter { $0.status != .planned && (filter == nil || $0.type == filter) }
            let ranked = Self.rank(touched)
            let unrated = touched.filter { $0.score == nil }

            List {
                Section {
                    ForEach(ranked, id: \.item) { place, item in
                        row(for: item, place: place)
                    }
                }
                .listSectionSeparator(.hidden, edges: .top)
                if !unrated.isEmpty {
                    Section("Not Rated") {
                        ForEach(unrated) { row(for: $0, place: nil) }
                    }
                }
            }
            .listStyle(.plain)
            .overlay {
                if touched.isEmpty { emptyState }
            }
            .navigationTitle("Ranked")
            .navigationDestination(for: Media.self) { MediaDetailView(media: $0) }
            .safeAreaBar(edge: .top) { TypeFilterBar(selection: $filter) }
            .sheet(item: $rating) { item in
                RatingSheet(media: item.media, marks: item.marks)
            }
            .removalDialog(for: removing, isPresented: Binding { removing != nil } set: { if !$0 { removing = nil } })
        }
    }

    private var emptyState: some View {
        ContentUnavailableView(
            "Nothing here yet", systemImage: filter?.icon ?? "list.number",
            description: Text("Works you have started, finished or rated show up here.")
        )
    }

    private func row(for item: LibraryItem, place: Int?) -> some View {
        NavigationLink(value: item.media) {
            HStack(spacing: Waywatch.Space.x3) {
                if let place {
                    Text(place, format: .number)
                        .font(.headline)
                        .foregroundStyle(.secondary)
                        .frame(minWidth: 24)
                }
                MediaRow(media: item.media)
                Spacer()
                if let score = item.score {
                    Text(score, format: .score)
                        .font(.system(.title2, design: .rounded, weight: .bold))
                } else {
                    Image(systemName: item.status.icon)
                        .foregroundStyle(item.status.color)
                        .accessibilityLabel(item.status.title(for: item.type))
                }
            }
            .monospacedDigit()
        }
        .swipeActions(edge: .leading) {
            Button("Rate", systemImage: "slider.horizontal.3") { rating = item }
                .tint(.accentColor)
        }
        .swipeActions(edge: .trailing) {
            // the red role would take the row away before the question is answered
            let hasTime = item.sessions?.isEmpty == false
            Button("Remove", systemImage: "trash", role: hasTime ? nil : .destructive) {
                if hasTime { removing = item } else { modelContext.removeFromLibrary(item.media) }
            }
            .tint(.red)
        }
    }

    /// Best first. Works that show the same number share a place: 1, 2, 2, 4
    private static func rank(_ items: [LibraryItem]) -> [(place: Int, item: LibraryItem)] {
        let scored = items
            .compactMap { item in item.score.map { (score: $0, item: item) } }
            .sorted { $0.score > $1.score }
        var places: [(place: Int, item: LibraryItem)] = []
        for (index, entry) in scored.enumerated() {
            let isTie = index > 0 && scored[index - 1].score.rounded() == entry.score.rounded()
            places.append((isTie ? places[index - 1].place : index + 1, entry.item))
        }
        return places
    }
}

#Preview {
    RankedView()
        .modelContainer(for: LibraryItem.self, inMemory: true)
}

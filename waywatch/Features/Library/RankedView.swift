//
//  RankedView.swift
//  waywatch
//
//  Everything the user has touched, best first. Plans are not here, they are on Home
//
import SwiftData
import SwiftUI

struct RankedView: View {

    @Query(sort: \LibraryItem.addedAt, order: .reverse) private var items: [LibraryItem]

    @State private var filter: MediaType?

    var body: some View {
        let touched = items.filter { $0.status != .planned && (filter == nil || $0.type == filter) }
        let unrated = touched.filter { $0.score == nil }

        List {
            Section {
                ForEach(Self.rank(touched), id: \.item) { place, item in
                    LibraryRow(item: item, place: place)
                }
            }
            .listSectionSeparator(.hidden, edges: .top)
            if !unrated.isEmpty {
                Section("Not Rated") {
                    ForEach(unrated) { LibraryRow(item: $0) }
                }
            }
        }
        .listStyle(.plain)
        .overlay {
            if touched.isEmpty { emptyState }
        }
        .navigationTitle("Ranked")
        .safeAreaBar(edge: .top) { TypeFilterBar(selection: $filter) }
    }

    private var emptyState: some View {
        ContentUnavailableView(
            "Nothing here yet", systemImage: filter?.icon ?? "list.number",
            description: Text("Works you have started, finished or rated show up here.")
        )
    }

    /// Best first. Works that show the same number share a place: 1, 2, 2, 4
    static func rank(_ items: [LibraryItem]) -> [(place: Int, item: LibraryItem)] {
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
    NavigationStack { RankedView() }
        .modelContainer(for: LibraryItem.self, inMemory: true)
}

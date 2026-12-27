//
//  RankedView.swift
//  waywatch
//
//  Everything the user has touched, best first. Plans are not here, they are on Home.
//  Works with the same score can be moved among themselves, see `Ranking`
//
import SwiftData
import SwiftUI

struct RankedView: View {

    @Environment(\.modelContext) private var modelContext
    @Query(sort: \LibraryItem.addedAt, order: .reverse) private var items: [LibraryItem]

    @State private var filter: MediaType?

    var body: some View {
        let touched = items.filter { $0.status != .planned && (filter == nil || $0.type == filter) }
        let unrated = touched.filter { $0.score == nil }
        let ranking = Ranking(items, type: filter)

        List {
            Section {
                // a row can't be dragged out of its own ForEach, so it stays among the works with the same score
                ForEach(ranking.groups) { group in
                    ForEach(group.entries) { entry in
                        LibraryRow(item: entry.item, place: entry.place)
                            .moveDisabled(group.entries.count < 2)
                            .contextMenu { moves(of: entry, in: group) }
                            .accessibilityActions { moves(of: entry, in: group) }
                    }
                    .onMove { rows, end in
                        guard let start = rows.first, start != end else { return }
                        // the end is a gap between rows, and the way down leads past the row before it
                        move(group.entries[start], to: end > start ? end - 1 : end, in: group)
                    }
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

    /// The same without dragging
    @ViewBuilder
    private func moves(of entry: Ranking.Entry, in group: Ranking.Group) -> some View {
        if let index = group.entries.firstIndex(where: { $0.id == entry.id }) {
            if index > 0 {
                Button("Move Up", systemImage: "arrow.up") { move(entry, to: index - 1, in: group) }
            }
            if index < group.entries.count - 1 {
                Button("Move Down", systemImage: "arrow.down") { move(entry, to: index + 1, in: group) }
            }
        }
    }

    private func move(_ entry: Ranking.Entry, to index: Int, in group: Ranking.Group) {
        withAnimation { modelContext.move(entry.item, toPlaceOf: group.entries[index].item, in: group) }
    }

    private var emptyState: some View {
        ContentUnavailableView(
            "Nothing here yet", systemImage: filter?.icon ?? "list.number",
            description: Text("Works you have started, finished or rated show up here.")
        )
    }
}

#Preview {
    NavigationStack { RankedView() }
        .modelContainer(for: LibraryItem.self, inMemory: true)
}

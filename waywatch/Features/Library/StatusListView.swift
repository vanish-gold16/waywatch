//
//  StatusListView.swift
//  waywatch
//
//  All works with the same status, the latest first
//
import SwiftData
import SwiftUI

struct StatusListView: View {

    let status: LibraryStatus

    @Query(sort: \LibraryItem.addedAt, order: .reverse) private var items: [LibraryItem]

    @State private var filter: MediaType?

    var body: some View {
        let visible = items.filter { $0.status == status && (filter == nil || $0.type == filter) }
        List(visible) { LibraryRow(item: $0) }
            .listStyle(.plain)
            .overlay {
                if visible.isEmpty { ContentUnavailableView("Nothing here", systemImage: filter?.icon ?? status.icon) }
            }
            .navigationTitle(status.listTitle)
            .safeAreaBar(edge: .top) { TypeFilterBar(selection: $filter) }
    }
}

extension LibraryStatus {
    /// For a list where films stand next to games
    var listTitle: String { self == .progress ? "In Progress" : title(for: .movie) }
}

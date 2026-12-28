//
//  HomeView.swift
//  waywatch
//
//  What to pick next: started works, plans and lists from the sources
//
import SwiftData
import SwiftUI

struct HomeView: View {

    @Query(sort: \LibraryItem.addedAt, order: .reverse) private var items: [LibraryItem]

    @State private var filter: MediaType?
    @State private var isPicking = false
    /// a new value makes every catalog shelf load again
    @State private var refresh = 0

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Waywatch.Space.x6) {
                    surpriseButton
                    LibraryShelf(title: "Continue", items: started)
                    LibraryShelf(title: "Up Next", items: items(with: .planned))
                    ForEach(filter.map { [$0] } ?? MediaType.allCases) { type in
                        CatalogShelf(list: .popular, type: type, refresh: refresh)
                        // without a filter one shelf of each type is enough
                        if filter != nil, type.hasTopRated {
                            CatalogShelf(list: .topRated, type: type, refresh: refresh)
                        }
                    }
                }
                .padding(.vertical, Waywatch.Space.x2)
            }
            .refreshable { refresh += 1 }
            .navigationTitle("Home")
            .navigationDestination(for: Media.self) { MediaDetailView(media: $0) }
            .opensPeople()
            .navigationDestination(for: CatalogDestination.self) { CatalogListView(destination: $0) }
            .safeAreaBar(edge: .top) { TypeFilterBar(selection: $filter) }
            .sheet(isPresented: $isPicking) { RandomPickSheet(type: filter) }
        }
    }

    private var surpriseButton: some View {
        Button {
            isPicking = true
        } label: {
            Label("Surprise Me", systemImage: "dice")
                .font(.headline)
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.glassProminent)
        .controlSize(.large)
        .padding(.horizontal, Waywatch.Space.x4)
    }

    /// What the user was busy with last goes first
    private var started: [LibraryItem] {
        items(with: .progress)
            // a work can have hundreds of sittings, so each one is asked only once
            .map { (item: $0, date: $0.lastActiveAt) }
            .sorted { $0.date > $1.date }
            .map(\.item)
    }

    private func items(with status: LibraryStatus) -> [LibraryItem] {
        items.filter { $0.status == status && (filter == nil || $0.type == filter) }
    }
}

#Preview {
    HomeView()
        .modelContainer(for: LibraryItem.self, inMemory: true)
}

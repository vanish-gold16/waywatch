//
//  CatalogListView.swift
//  waywatch
//
//  A whole list from a source, loaded page by page
//
import SwiftUI

struct CatalogDestination: Hashable {
    let list: CatalogList
    let type: MediaType

    var title: String {
        switch list {
        case .popular: "Popular \(type.pluralTitle)"
        case .topRated: "Top Rated \(type.pluralTitle)"
        }
    }
}

struct CatalogListView: View {

    let destination: CatalogDestination

    @State private var media: [Media] = []
    @State private var nextPage = 1
    @State private var isComplete = false
    @State private var failure: String?

    var body: some View {
        List {
            ForEach(media) { media in
                NavigationLink(value: media) { MediaRow(media: media) }
            }
            if let failure {
                Button("\(failure) Try again", systemImage: "arrow.clockwise") { self.failure = nil }
            } else if !isComplete {
                ProgressView()
                    .frame(maxWidth: .infinity)
                    // a new page brings a new id, and the task runs again while the spinner is on screen
                    .id(nextPage)
                    .task { await loadNextPage() }
            }
        }
        .listStyle(.plain)
        .navigationTitle(destination.title)
        .navigationBarTitleDisplayMode(.inline)
    }

    private func loadNextPage() async {
        do {
            let page = try await Catalog.list(destination.list, type: destination.type, page: nextPage)
            // lists change while they are being read, and a work can move to the next page
            let known = Set(media.map(\.id))
            media += page.filter { !known.contains($0.id) }
            isComplete = page.isEmpty
            nextPage += 1
        } catch {
            if !Task.isCancelled { failure = error.localizedDescription }
        }
    }
}

#Preview {
    NavigationStack {
        CatalogListView(destination: .init(list: .topRated, type: .manga))
    }
}
